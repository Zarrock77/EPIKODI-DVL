"""The extension routes (#384): list, install, start, stop and remove through the HTTP API, and read a package
before it is installed (#469)."""

import asyncio
import hashlib
import logging
import tempfile
import time

import pytest
from authed import LOCAL, LOCAL_HEADERS, authed
from extension_package import SDK, build, manifest, pack

from mediad.api import extensions as routes
from mediad.api.app import create_app

GOOD = "org.dvl.test.good"


def _install(client, path, permissions, sha256=None):
    with path.open("rb") as file:
        return client.post(
            "/extensions",
            files={"package": ("good.dvlx", file, "application/zip")},
            data={"permissions": permissions} | ({"sha256": sha256} if sha256 else {}),
        )


def test_the_list_is_empty_at_first():
    assert authed(create_app(LOCAL)).get("/extensions").json() == {"items": []}


def test_an_invalid_package_answers_422_with_every_problem(tmp_path):
    path = build(tmp_path, manifest(version="1.0", permissions=["network:192.168.1.2"]))
    answer = _install(authed(create_app(LOCAL)), path, [])
    assert answer.status_code == 422
    assert answer.json() == {
        "code": "invalid_package",
        "detail": [
            {"loc": "version", "msg": "must be a semantic version such as 1.0.0 or 2.1.0-beta.1"},
            {"loc": "permissions[0]", "msg": '"network:192.168.1.2": an IP address is not allowed, use a host name'},
        ],
    }


def _inspect(client, path):
    with path.open("rb") as file:
        return client.post("/extensions/inspect", files={"package": ("hello.dvlx", file, "application/zip")})


def test_a_package_is_read_without_being_installed(tmp_path, monkeypatch):
    uploads = tmp_path / "uploads"
    uploads.mkdir()
    monkeypatch.setattr(tempfile, "tempdir", str(uploads))
    # No Deno: reading a package runs nothing.
    client = authed(create_app(LOCAL, db_path=tmp_path / "data" / "mediad.db", deno=tmp_path / "no-deno.exe"))
    before = sorted(p.name for p in (tmp_path / "data").iterdir())
    path = build(tmp_path, manifest(permissions=["storage", "network:api.example.org"]))
    answer = _inspect(client, path)
    assert answer.status_code == 200
    assert answer.json() == {
        "id": "org.dvl.hello", "name": "Hello", "version": "1.0.0", "author": "DVL team", "description": "Says hello.",
        "type": "widget", "permissions": ["storage", "network:api.example.org"], "installed_version": None,
        "sha256": hashlib.sha256(path.read_bytes()).hexdigest(),
    }  # fmt: skip
    assert client.get("/extensions").json() == {"items": []}
    assert list(uploads.iterdir()) == []
    assert sorted(p.name for p in (tmp_path / "data").iterdir()) == before


def test_reading_a_package_gives_the_errors_of_an_installation(tmp_path, monkeypatch):
    client = authed(create_app(LOCAL))
    path = build(tmp_path, manifest(version="1.0", permissions=["network:192.168.1.2"]))
    refused = _inspect(client, path)
    assert refused.status_code == 422
    assert refused.json() == _install(client, path, []).json()
    monkeypatch.setattr(routes, "MAX_PACKAGE_BYTES", 100)
    answer = _inspect(client, build(tmp_path))
    assert (answer.status_code, answer.json()["code"]) == (413, "too_large")


def test_reading_a_package_says_which_version_is_installed(tmp_path, fake_child):
    app = create_app(LOCAL, db_path=tmp_path / "data" / "mediad.db", deno=fake_child)
    with authed(app) as client:
        assert _install(client, build(tmp_path, manifest(permissions=[])), []).status_code == 201
        newer = build(tmp_path, manifest(version="2.0.0", permissions=["storage"]))
        answer = _inspect(client, newer).json()
        assert (answer["version"], answer["installed_version"]) == ("2.0.0", "1.0.0")
        assert _install(client, newer, ["storage"]).status_code == 409


def test_a_package_that_changed_since_it_was_read_is_refused(tmp_path):
    client = authed(create_app(LOCAL))
    accepted = _inspect(client, build(tmp_path, manifest(permissions=["storage"]))).json()["permissions"]
    changed = build(tmp_path, manifest(permissions=["storage", "library.read"]))
    answer = _install(client, changed, accepted)
    assert (answer.status_code, answer.json()["code"]) == (422, "permissions_not_accepted")
    assert client.get("/extensions").json() == {"items": []}


def test_another_package_with_the_same_permissions_is_refused(tmp_path, fake_child):
    app = create_app(LOCAL, db_path=tmp_path / "data" / "mediad.db", deno=fake_child)
    with authed(app) as client:
        shown = _inspect(client, build(tmp_path, manifest(permissions=["storage"]))).json()
        # The file is replaced before the installation: other code, the same permissions.
        other = build(tmp_path, manifest(permissions=["storage"]), files={"main.ts": b"// other code\n"})
        answer = _install(client, other, shown["permissions"], shown["sha256"])
        assert (answer.status_code, answer.json()["code"]) == (422, "package_changed")
        assert client.get("/extensions").json() == {"items": []}
        again = _inspect(client, other).json()
        assert _install(client, other, again["permissions"], again["sha256"].upper()).status_code == 201


def test_the_accepted_permissions_must_be_the_declared_ones(tmp_path):
    path = build(tmp_path, manifest(permissions=["storage", "widget"]))
    answer = _install(authed(create_app(LOCAL)), path, ["widget"])
    assert (answer.status_code, answer.json()["code"]) == (422, "permissions_not_accepted")


def test_a_package_over_the_limit_answers_413(tmp_path, monkeypatch):
    monkeypatch.setattr(routes, "MAX_PACKAGE_BYTES", 100)
    answer = _install(authed(create_app(LOCAL)), build(tmp_path), ["widget"])
    assert (answer.status_code, answer.json()["code"]) == (413, "too_large")


def test_without_the_runtime_an_install_answers_503(tmp_path):
    client = authed(create_app(LOCAL, deno=tmp_path / "no-deno.exe"))
    answer = _install(client, build(tmp_path), ["widget"])
    assert (answer.status_code, answer.json()["code"]) == (503, "runtime_missing")
    assert client.get("/extensions").json() == {"items": []}


def test_unknown_extensions_answer_404():
    client = authed(create_app(LOCAL))
    for answer in (client.post("/extensions/x.y/start"), client.post("/extensions/x.y/stop"),
                   client.delete("/extensions/x.y")):  # fmt: skip
        assert (answer.status_code, answer.json()["code"]) == (404, "not_found")


def test_the_whole_lifecycle_through_the_api_with_its_events(tmp_path, deno):
    app = create_app(LOCAL, db_path=tmp_path / "data" / "mediad.db", deno=deno)
    with authed(app) as client, client.websocket_connect("/ws/events", headers=LOCAL_HEADERS) as events:
        assert events.receive_json()["type"] == "snapshot"
        installed = _install(client, pack(tmp_path, "good"), ["storage"])
        assert installed.status_code == 201
        assert installed.json() == {
            "id": GOOD, "name": "Test good", "version": "1.0.0", "type": "widget", "state": "running",
            "permissions": ["storage"], "failure": None,
        }  # fmt: skip
        assert _install(client, pack(tmp_path, "good"), ["storage"]).status_code == 409
        assert [e["id"] for e in client.get("/extensions").json()["items"]] == [GOOD]
        assert client.post(f"/extensions/{GOOD}/stop").json()["state"] == "stopped"
        assert client.post(f"/extensions/{GOOD}/start").json()["state"] == "running"
        assert client.delete(f"/extensions/{GOOD}").status_code == 204
        assert client.get("/extensions").json() == {"items": []}
        states = [events.receive_json() for _ in range(5)]
        assert [(e["type"], e["extension_id"], e["state"]) for e in states] == [
            ("extension.changed", GOOD, s) for s in ("installed", "running", "stopped", "running", "removed")
        ]
        assert [e["seq"] for e in states] == sorted(e["seq"] for e in states)


def test_a_report_of_the_player_reaches_the_sdk_handler_of_an_extension(tmp_path, deno, caplog):
    main = 'import { on, serve } from "./dvl.ts";\n'
    main += 'on("playback.started", (p) => console.log("started", p.title, p.duration_ms));\nawait serve();\n'
    package = build(tmp_path, manifest(permissions=["playback.read"]),
                    {"main.ts": main.encode(), "dvl.ts": SDK.read_bytes()})  # fmt: skip
    app = create_app(LOCAL, db_path=tmp_path / "data" / "mediad.db", deno=deno)
    with caplog.at_level(logging.INFO, logger="mediad.extensions"), authed(app) as client:
        assert _install(client, package, ["playback.read"]).status_code == 201
        with client.websocket_connect("/ws/player", headers=LOCAL_HEADERS) as player:
            player.send_json({"type": "started", "title": "Spring", "kind": "movie", "duration_ms": 464000})
            for _ in range(100):
                if "started Spring 464000" in caplog.text:
                    break
                time.sleep(0.05)
    assert "extension org.dvl.hello: 'started Spring 464000'" in caplog.text


def _post_raw(app, path: str, headers: list[tuple[bytes, bytes]], chunks: int) -> tuple:
    """POST to `path` straight to the ASGI app: (status, how many body chunks the app asked for)."""
    asked, sent, chunk = [0], [], b"x" * 1024 * 1024

    async def receive():
        asked[0] += 1
        return {"type": "http.request", "body": chunk, "more_body": asked[0] < chunks}

    async def send(message):
        sent.append(message)

    scope = {"type": "http", "method": "POST", "path": path, "raw_path": path.encode(),
             "query_string": b"", "headers": headers, "client": ("127.0.0.1", 1), "server": ("127.0.0.1", 8000),
             "scheme": "http", "http_version": "1.1", "root_path": ""}  # fmt: skip
    asyncio.run(app(scope, receive, send))
    return sent[0]["status"], asked[0]


@pytest.mark.parametrize("path", ["/extensions", "/extensions/inspect"])
def test_an_upload_without_the_local_token_is_refused_before_its_body_is_read(path):
    multipart = (b"content-type", b"multipart/form-data; boundary=x")
    status, asked = _post_raw(create_app(LOCAL), path, [multipart, (b"content-length", b"314572800")], chunks=300)
    assert (status, asked) == (401, 0)  # nothing of the 300 MB was read


@pytest.mark.parametrize("path", ["/extensions", "/extensions/inspect"])
def test_an_upload_larger_than_a_package_is_cut_even_without_a_length(path):
    headers = [(b"content-type", b"multipart/form-data; boundary=x"), (b"authorization", f"Bearer {LOCAL}".encode())]
    status, asked = _post_raw(create_app(LOCAL), path, headers, chunks=300)  # chunked: no content-length
    assert status == 413 and asked <= routes.MAX_UPLOAD_BYTES // (1024 * 1024) + 1
