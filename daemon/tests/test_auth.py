import hashlib
import re

import pytest
from authed import LOCAL, LOCAL_HEADERS, authed, bearer
from fastapi.testclient import TestClient
from starlette.websockets import WebSocketDisconnect

from mediad.app import create_app, create_app_from_env
from mediad.auth import Auth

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
DEVICE_OK = [("GET", "/sources", None), ("POST", "/sources/x/scan", None), ("GET", "/player", None),
             ("POST", "/player/play", PLAY)]
LOCAL_ONLY = [("POST", "/sources", {"url": "http://nas/m"}), ("POST", "/pairing", None),
              ("GET", "/devices", None), ("DELETE", "/devices/x", None)]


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
    client = TestClient(create_app_from_env())
    assert client.get("/player", headers=bearer("from-env")).status_code == 200
    assert client.get("/player", headers=bearer(LOCAL)).status_code == 401


def test_a_token_is_generated_and_printed_once_when_unset(monkeypatch, capsys):
    monkeypatch.delenv("MEDIAD_LOCAL_TOKEN", raising=False)
    monkeypatch.setenv("MEDIAD_MDNS", "off")
    client = TestClient(create_app_from_env())
    printed = re.findall(r"MEDIAD_LOCAL_TOKEN=([0-9a-f]{64})", capsys.readouterr().out)
    assert len(printed) == 1
    assert client.get("/player", headers=bearer(printed[0])).status_code == 200


def test_an_empty_token_is_refused_at_startup():
    with pytest.raises(ValueError):
        create_app("")


# The time rules are tested on Auth with a fake clock, without HTTP.


def test_a_code_expires_after_120_seconds():
    clock = Clock()
    auth = Auth(LOCAL, clock)
    code = auth.new_code()
    clock.now += 119
    assert auth.pair(code, "Phone") is not None  # still valid one second before the end
    code = auth.new_code()
    clock.now += 120
    assert auth.pair(code, "Phone") is None
    assert len(auth.devices) == 1


def test_a_new_code_replaces_the_active_one():
    auth = Auth(LOCAL)
    old = auth.new_code()
    new = auth.new_code()
    if old != new:  # one chance in a million that they match
        assert auth.pair(old, "Phone") is None
    assert auth.pair(new, "Phone") is not None


def test_five_wrong_codes_invalidate_the_active_code():
    auth = Auth(LOCAL)
    code = auth.new_code()
    wrong = "000000" if code != "000000" else "111111"
    for _ in range(5):
        assert auth.pair(wrong, "Phone") is None
    assert auth.pair(code, "Phone") is None  # even the right one is refused now
    assert auth.pair(auth.new_code(), "Phone") is not None  # a new code starts with a clean count


def test_four_wrong_codes_do_not_lock_out():
    auth = Auth(LOCAL)
    code = auth.new_code()
    wrong = "000000" if code != "000000" else "111111"
    for _ in range(4):
        auth.pair(wrong, "Phone")
    assert auth.pair(code, "Phone") is not None


def test_only_a_hash_of_the_device_token_is_kept():
    auth = Auth(LOCAL)
    device, token = auth.pair(auth.new_code(), "Phone")
    assert device.token_hash == hashlib.sha256(token.encode()).digest()
    assert token not in repr(device)


def test_events_are_logged_without_any_secret(anon, local, caplog):
    caplog.set_level("INFO", logger="mediad")
    code = local.post("/pairing").json()["code"]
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
    for secret in (code, body["token"], LOCAL):
        assert secret not in log
