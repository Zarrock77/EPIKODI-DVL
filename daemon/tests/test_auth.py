import hashlib
import re
import socket
from pathlib import Path

import pytest
from authed import LOCAL, LOCAL_HEADERS, authed, bearer
from fastapi.testclient import TestClient
from starlette.websockets import WebSocketDisconnect

from mediad import config
from mediad.api import mdns
from mediad.api.app import create_app, create_app_from_settings
from mediad.api.attempts import TooManyAttempts
from mediad.api.auth import Auth

IP = "192.168.0.7"
PLAY = {"url": "http://nas/a.mp4", "title": "A"}


class Clock:
    def __init__(self):
        self.now = 1000.0

    def __call__(self):
        return self.now


def _pair(client, code, name="Phone"):
    return client.post("/pair", json={"code": code, "device_name": name})


def _paired_device(local):
    """Pair a phone through the whole flow; returns its device_id and Authorization headers."""
    code = local.post("/pairing").json()["code"]
    body = _pair(local, code).json()
    return body["device_id"], bearer(body["token"])


@pytest.fixture
def anon():
    """A client with no token."""
    return TestClient(create_app(LOCAL))


@pytest.fixture
def local(anon):
    """The same app, driven with the local token."""
    return authed(anon.app)


# (method, path, body) of the routes a device may call, and of the local-only ones
DEVICE_OK = [
    ("GET", "/sources", None),
    ("POST", "/sources/x/index", None),
    ("GET", "/sources/x/index", None),
    ("GET", "/player", None),
    ("POST", "/player/play", PLAY),
    ("POST", "/player/stop", None),
    ("POST", "/player/seek", {"delta_ms": 10000}),
    ("POST", "/player/volume", {"delta": 5}),
    ("POST", "/player/audio-track", {"id": "2"}),
    ("POST", "/player/subtitles", {"id": None}),
    ("POST", "/remote/key", {"key": "ok"}),
    ("GET", "/movies", None),
    ("GET", "/movies/1", None),  # numeric ids: "x" would be a 422
    ("GET", "/series", None),
    ("GET", "/series/1", None),
    ("GET", "/seasons/1/episodes", None),
    ("GET", "/media", None),
    ("GET", "/media/1/subtitles", None),
    ("GET", "/continue-watching", None),
    ("GET", "/profiles", None),
    ("GET", "/profiles/active", None),
    ("GET", "/profiles/1/settings", None),
    ("GET", "/avatars", None),
    ("GET", "/avatars/x", None),
    ("GET", "/images/1?size=thumb", None),
    ("GET", "/extensions", None),
    ("GET", "/extensions/x/settings", None),
    ("GET", "/extensions/x/assets/x", None),
    ("GET", "/widgets", None),
]
FOLDER = {"kind": "local", "url": str(Path(__file__).parent), "name": "Tests", "content": "mixed"}
LOCAL_ONLY = [
    # A local folder: the index that adding starts stays offline (a share URL would be resolved).
    ("POST", "/sources", FOLDER),
    ("POST", "/sources/check", FOLDER),
    ("GET", "/folders", None),
    ("DELETE", "/sources/x", None),
    ("POST", "/pairing", None),
    ("GET", "/devices", None),
    ("DELETE", "/devices/x", None),
    ("POST", "/profiles", {"name": "Guest"}),
    ("PATCH", "/profiles/1", {"name": "Renamed"}),
    ("DELETE", "/profiles/1", None),
    ("POST", "/profiles/1/activate", None),
    ("PATCH", "/profiles/1/settings", {"theme": "repere"}),
    ("POST", "/extensions", None),  # no package: a 422 for the local token
    ("POST", "/extensions/inspect", None),
    ("POST", "/extensions/x/start", None),
    ("POST", "/extensions/x/stop", None),
    ("DELETE", "/extensions/x", None),
    ("PATCH", "/extensions/x/settings", {}),
    ("POST", "/widgets/x/actions/x", None),
]


def test_health_and_pair_are_open(anon):
    assert anon.get("/health").status_code == 200
    assert _pair(anon, "123456").status_code == 401  # refused for the code, not for a missing token


@pytest.mark.parametrize(("method", "path", "body"), DEVICE_OK + LOCAL_ONLY)
def test_no_token_or_a_wrong_one_is_a_401(anon, method, path, body):
    for headers in ({}, bearer("wrong"), {"Authorization": f"Basic {LOCAL}"}, {"Authorization": "Bearer"}):
        response = anon.request(method, path, json=body, headers=headers)
        assert response.status_code == 401
        assert response.headers["www-authenticate"] == "Bearer"


@pytest.mark.parametrize(("method", "path", "body"), LOCAL_ONLY)
def test_a_device_token_is_a_403_on_local_only_routes(anon, local, method, path, body):
    _, headers = _paired_device(local)
    assert anon.request(method, path, json=body, headers=headers).status_code == 403


@pytest.mark.parametrize(("method", "path", "body"), DEVICE_OK)
def test_a_device_token_passes_where_a_device_is_allowed(anon, local, method, path, body):
    _, headers = _paired_device(local)
    # 200, 404 or 409 all prove the request went through authentication
    assert anon.request(method, path, json=body, headers=headers).status_code in (200, 404, 409)


@pytest.mark.parametrize(("method", "path", "body"), DEVICE_OK + LOCAL_ONLY)
def test_the_local_token_is_allowed_everywhere(local, method, path, body):
    assert local.request(method, path, json=body).status_code not in (401, 403)


def test_every_route_is_listed_here_or_open(anon):
    """A new route must be added to the tables above (or be /health, /pair): no route is forgotten."""
    open_routes = {"/health", "/pair"}
    known = {re.sub(r"/\d+(?=/|$)", "/x", path.partition("?")[0]) for _, path, _ in DEVICE_OK + LOCAL_ONLY}
    for route in anon.app.routes:
        path = re.sub(r"\{[^}]+\}", "x", route.path)
        assert path in open_routes | known | {
            "/ws/player",
            "/ws/events",  # its handshake is tested in test_events.py
            "/sources/x/stream",
            "/player/pause",
            "/player/resume",
            "/openapi.json",
        }, route.path


def test_the_schema_needs_a_token_and_no_docs_page_is_served(anon, local):
    assert anon.get("/openapi.json").status_code == 401
    assert "/health" in local.get("/openapi.json").json()["paths"]
    assert anon.get("/docs").status_code == 404 and anon.get("/redoc").status_code == 404


def test_the_player_websocket_is_local_only(anon, local):
    _, headers = _paired_device(local)
    for bad in ({}, bearer("wrong"), headers):
        with pytest.raises(WebSocketDisconnect), anon.websocket_connect("/ws/player", headers=bad):
            pass
    with anon.websocket_connect("/ws/player", headers=LOCAL_HEADERS):
        assert local.get("/player").json()["connected"] is True


def test_pairing_flow_gives_a_working_token(anon, local):
    pairing = local.post("/pairing").json()
    assert re.fullmatch(r"\d{6}", pairing["code"]) and pairing["expires_in"] == 120

    body = _pair(anon, pairing["code"], "Pixel").json()

    assert set(body) == {"device_id", "token"}
    assert anon.get("/player", headers=bearer(body["token"])).status_code == 200
    assert local.get("/devices").json() == [{"id": body["device_id"], "name": "Pixel"}]


def test_the_pairing_uri_carries_the_lan_address_port_and_code():
    local = authed(create_app(LOCAL, host="192.168.1.20", port=8123))
    pairing = local.post("/pairing").json()
    assert pairing["pairing_uri"] == f"mediad://pair?v=1&host=192.168.1.20&port=8123&code={pairing['code']}"


def test_bound_to_every_interface_the_uri_carries_the_advertised_address(monkeypatch):
    monkeypatch.setattr(mdns, "advertised_address", lambda host: "10.0.0.5" if host == "0.0.0.0" else host)
    local = authed(create_app(LOCAL, host="0.0.0.0", port=8000))
    assert "host=10.0.0.5&port=8000&" in local.post("/pairing").json()["pairing_uri"]


@pytest.mark.parametrize("host", ["127.0.0.1", "localhost", "0.0.0.0"])
def test_no_pairing_uri_when_no_phone_can_reach_the_daemon(monkeypatch, host):
    if host == "0.0.0.0":  # every interface on a machine with no network
        monkeypatch.setattr(mdns, "advertised_address", lambda _: "127.0.0.1")
    pairing = authed(create_app(LOCAL, host=host)).post("/pairing").json()
    assert pairing["pairing_uri"] is None
    assert re.fullmatch(r"\d{6}", pairing["code"])  # the code still works on the same machine


def test_no_pairing_uri_when_mdns_is_off_as_in_a_container(monkeypatch):
    monkeypatch.setenv("MEDIAD_LOCAL_TOKEN", LOCAL)
    monkeypatch.setenv("MEDIAD_HOST", "0.0.0.0")
    monkeypatch.setenv("MEDIAD_MDNS", "off")
    monkeypatch.setattr(mdns, "advertised_address", lambda _: "172.17.0.2")  # the container's own address
    pairing = authed(create_app_from_settings(config.load())).post("/pairing").json()
    assert pairing["pairing_uri"] is None and re.fullmatch(r"\d{6}", pairing["code"])


def test_a_failed_address_lookup_gives_the_code_without_a_qr_code(monkeypatch):
    def ipv6_bind(_):
        raise socket.gaierror("IPv4 only")

    monkeypatch.setattr(mdns, "advertised_address", ipv6_bind)
    response = authed(create_app(LOCAL, host="::")).post("/pairing")
    assert response.status_code == 200
    assert response.json()["pairing_uri"] is None


def test_a_code_is_single_use(anon, local):
    code = local.post("/pairing").json()["code"]
    assert _pair(anon, code).status_code == 200
    assert _pair(anon, code).status_code == 401


def test_pair_without_any_code_requested_is_a_401(anon):
    assert _pair(anon, "123456").status_code == 401


def test_pair_needs_a_device_name(anon, local):
    code = local.post("/pairing").json()["code"]
    assert anon.post("/pair", json={"code": code, "device_name": ""}).status_code == 422
    assert anon.post("/pair", json={"code": code}).status_code == 422


def test_revoking_a_device_stops_its_token(anon, local):
    device_id, headers = _paired_device(local)
    assert anon.get("/player", headers=headers).status_code == 200

    assert local.delete(f"/devices/{device_id}").status_code == 204

    assert anon.get("/player", headers=headers).status_code == 401
    assert local.get("/devices").json() == []
    assert local.delete(f"/devices/{device_id}").status_code == 404


def test_the_local_token_comes_from_the_environment(monkeypatch):
    monkeypatch.setenv("MEDIAD_LOCAL_TOKEN", "from-env")
    monkeypatch.setenv("MEDIAD_MDNS", "off")
    client = TestClient(create_app_from_settings(config.load()))
    assert client.get("/player", headers=bearer("from-env")).status_code == 200
    assert client.get("/player", headers=bearer(LOCAL)).status_code == 401


def test_a_token_is_generated_and_printed_once_when_unset(monkeypatch, capsys):
    monkeypatch.delenv("MEDIAD_LOCAL_TOKEN", raising=False)
    monkeypatch.setenv("MEDIAD_MDNS", "off")
    client = TestClient(create_app_from_settings(config.load()))
    printed = re.findall(r"MEDIAD_LOCAL_TOKEN=([0-9a-f]{64})", capsys.readouterr().out)
    assert len(printed) == 1
    assert client.get("/player", headers=bearer(printed[0])).status_code == 200


def test_paired_devices_survive_a_restart_and_revocation_too(tmp_path):
    db = tmp_path / "devices.db"
    first = authed(create_app(LOCAL, db_path=db))
    kept, kept_headers = _paired_device(first)
    revoked, revoked_headers = _paired_device(first)
    first.delete(f"/devices/{revoked}")

    restarted = authed(create_app(LOCAL, db_path=db))
    assert restarted.get("/devices").json() == [{"id": kept, "name": "Phone"}]
    assert restarted.get("/player", headers=kept_headers).status_code == 200
    assert restarted.get("/player", headers=revoked_headers).status_code == 401


def test_the_env_factory_creates_the_database_at_mediad_db(tmp_path, monkeypatch):
    monkeypatch.setenv("MEDIAD_LOCAL_TOKEN", LOCAL)
    monkeypatch.setenv("MEDIAD_MDNS", "off")
    monkeypatch.setenv("MEDIAD_DB", str(tmp_path / "sub" / "mediad.db"))
    create_app_from_settings(config.load())
    assert (tmp_path / "sub" / "mediad.db").is_file()


def test_an_empty_token_is_refused_at_startup():
    with pytest.raises(ValueError):
        create_app("")


# The time rules are tested on Auth with a fake clock, without HTTP.


def test_a_code_expires_after_120_seconds():
    clock = Clock()
    auth = Auth(LOCAL, clock)
    code = auth.new_code()
    clock.now += 119
    assert auth.pair(code, "Phone", IP) is not None  # still valid one second before the end
    code = auth.new_code()
    clock.now += 120
    assert auth.pair(code, "Phone", IP) is None
    assert len(auth.devices) == 1


def test_a_new_code_replaces_the_active_one():
    auth = Auth(LOCAL)
    old = auth.new_code()
    new = auth.new_code()
    if old != new:  # one chance in a million that they match
        assert auth.pair(old, "Phone", IP) is None
    assert auth.pair(new, "Phone", IP) is not None


def _wrong(code):
    return "000000" if code != "000000" else "111111"


def test_five_wrong_codes_block_that_address_for_five_minutes():
    clock = Clock()
    auth = Auth(LOCAL, clock)
    code = auth.new_code()
    for _ in range(5):
        assert auth.pair(_wrong(code), "Phone", IP) is None
    with pytest.raises(TooManyAttempts) as blocked:
        auth.pair(code, "Phone", IP)  # even the right code is refused now
    assert blocked.value.retry_after == 300
    clock.now += 299
    with pytest.raises(TooManyAttempts) as blocked:
        auth.pair(code, "Phone", IP)
    assert blocked.value.retry_after == 1
    clock.now += 1
    assert auth.pair(auth.new_code(), "Phone", IP) is not None  # the block is over (the first code expired)


def test_retry_after_is_not_rounded_up_by_float_error():
    clock = Clock()
    clock.now = 8161.962517661547  # (now + 300) - now == 300.0000000000009 at this value
    auth = Auth(LOCAL, clock)
    code = auth.new_code()
    for _ in range(5):
        auth.pair(_wrong(code), "Phone", IP)
    with pytest.raises(TooManyAttempts) as blocked:
        auth.pair(code, "Phone", IP)
    assert blocked.value.retry_after == 300


def test_a_blocked_address_does_not_block_the_others():
    auth = Auth(LOCAL)
    code = auth.new_code()
    for _ in range(5):
        auth.pair(_wrong(code), "Phone", "10.0.0.1")
    assert auth.pair(code, "Phone", "10.0.0.2") is not None


def test_four_wrong_codes_do_not_block_and_a_success_resets_the_count():
    auth = Auth(LOCAL)
    code = auth.new_code()
    for _ in range(4):
        auth.pair(_wrong(code), "Phone", IP)
    assert auth.pair(code, "Phone", IP) is not None
    code = auth.new_code()
    for _ in range(4):  # 4 + 4 would block without the reset
        assert auth.pair(_wrong(code), "Phone", IP) is None
    assert auth.pair(code, "Phone", IP) is not None


def test_thirty_wrong_codes_from_anywhere_cancel_the_active_code():
    auth = Auth(LOCAL)
    code = auth.new_code()
    for n in range(29):
        auth.pair(_wrong(code), "Phone", f"10.0.0.{n}")  # one wrong code per address: no block
    assert auth.pair(_wrong(code), "Phone", "10.0.1.1") is None  # the 30th
    assert auth.pair(code, "Phone", "10.0.2.2") is None  # the code is gone
    assert auth.pair(auth.new_code(), "Phone", "10.0.2.2") is not None  # a new code starts a clean count


def test_the_sixth_wrong_code_over_http_is_a_429_with_retry_after(local, caplog):
    anon = TestClient(local.app)
    code = local.post("/pairing").json()["code"]
    for _ in range(5):
        assert _pair(anon, _wrong(code)).status_code == 401
    refused = _pair(anon, code)
    assert refused.status_code == 429
    assert int(refused.headers["Retry-After"]) == 300
    assert "pairing blocked for testclient" in caplog.text
    assert code not in caplog.text


def test_only_a_hash_of_the_device_token_is_kept():
    auth = Auth(LOCAL)
    device, token = auth.pair(auth.new_code(), "Phone", IP)
    assert device.token_hash == hashlib.sha256(token.encode()).digest()
    assert token not in repr(device)


def test_events_are_logged_without_any_secret(caplog):
    caplog.set_level("INFO", logger="mediad")
    local = authed(create_app(LOCAL, host="192.168.1.20"))
    anon = TestClient(local.app)
    pairing = local.post("/pairing").json()
    code = pairing["code"]
    _pair(anon, "999999" if code != "999999" else "000000", "Evil\nphone")
    body = _pair(anon, code, "Pixel").json()
    anon.get("/sources")  # refused
    local.delete(f"/devices/{body['device_id']}")

    log = caplog.text
    assert "pairing code issued" in log
    assert "pairing refused" in log
    assert f"device paired: {body['device_id']} 'Pixel'" in log
    assert "refused GET '/sources'" in log
    assert f"device revoked: {body['device_id']}" in log
    assert r"Evil\nphone" in log  # a name with a line break cannot forge a log line
    for secret in (code, pairing["pairing_uri"], body["token"], LOCAL):
        assert secret not in log
