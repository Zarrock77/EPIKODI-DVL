"""No share login in clear in the database, the logs, the API answers or the events (#368, ADR 0008).

One WebDAV source with easy-to-spot values goes through the whole path: index, stream, a wrong
password and an unreachable share (refused by the connection check), a restart on the same database,
the share stopped, a migration backup and the removal.
Then every byte the daemon wrote or answered is searched for both values.
"""

import base64
import logging
import shutil
import socket
import sqlite3

from authed import LOCAL, LOCAL_HEADERS, authed, webdav

from mediad.api.app import create_app
from mediad.db import MIGRATIONS, migrate, migrations

USER, PASSWORD = "canary-user-4e1b", "S3cret-canary-9d27f"
BASIC = base64.b64encode(f"{USER}:{PASSWORD}".encode())  # the login as an `Authorization: Basic` header carries it
CANARIES = (USER, PASSWORD, USER.encode(), PASSWORD.encode(), BASIC, BASIC.decode())


class Recorder:
    """A test client that keeps every answer: status line, headers and body."""

    def __init__(self, app) -> None:
        self.client = authed(app)
        self.seen: list[str] = []

    def __getattr__(self, method: str):
        def call(*args, **kwargs):
            response = getattr(self.client, method)(*args, **kwargs)
            self.seen.append(f"{response.status_code} {dict(response.headers)} {response.text}")
            return response

        return call

    def events(self) -> None:
        with self.client.websocket_connect("/ws/events", headers=LOCAL_HEADERS) as ws:
            self.seen.append(ws.receive_text())  # the snapshot; nothing else is published without a player


def _closed_port() -> int:
    with socket.socket() as s:
        s.bind(("127.0.0.1", 0))
        return s.getsockname()[1]  # nothing listens on it once the socket is closed


def _database_files(folder) -> dict[str, bytes]:
    return {p.name: p.read_bytes() for p in folder.iterdir() if p.name.startswith("mediad.db")}


def _assert_clean(where: str, data: str | bytes) -> None:
    for canary in CANARIES:
        if type(canary) is type(data):
            assert canary not in data, f"{canary!r} found in {where}"


def test_a_share_login_never_appears_in_clear(tmp_path, webdav_server, caplog):
    caplog.set_level(logging.DEBUG)  # every logger, httpx and httpcore included
    data = tmp_path / "data"
    data.mkdir()
    db = data / "mediad.db"
    library = tmp_path / "share"
    library.mkdir()
    (library / "Big.Buck.Bunny.2008.mkv").write_bytes(b"x" * 10)
    movie = {"path": "/Big.Buck.Bunny.2008.mkv"}
    files: dict[str, bytes] = {}

    with webdav_server(tmp_path, {USER: PASSWORD}) as url:
        share = f"{url}/share"
        client = Recorder(create_app(LOCAL, db_path=db))
        sid = client.post("/sources", json=webdav(share, username=USER, password=PASSWORD)).json()["id"]
        assert client.get(f"/sources/{sid}/index").json()["state"] == "done"
        assert client.get(f"/sources/{sid}/stream", params=movie).status_code == 200
        # Failures: a refused login, and a share nobody answers. Both are refused by the connection check.
        down = f"http://127.0.0.1:{_closed_port()}/share"
        for address, password in ((share, PASSWORD + "-wrong"), (down, PASSWORD)):
            for route in ("/sources/check", "/sources"):
                assert client.post(route, json=webdav(address, username=USER, password=password)).status_code == 502
        # Invalid bodies are answered without echoing what was sent.
        assert client.post("/sources", json=webdav(f"http://{USER}:{PASSWORD}@nas/m")).status_code == 422
        assert client.post("/sources", json={**webdav(share), "name": "", "password": PASSWORD}).status_code == 422
        client.get("/sources")
        client.get("/openapi.json")
        client.events()
        files |= {f"{k} (running)": v for k, v in _database_files(data).items()}

        # A restart on the same database, which reads the login again.
        client = Recorder(create_app(LOCAL, db_path=db))
        client.post(f"/sources/{sid}/index")
        assert client.get(f"/sources/{sid}/index").json()["state"] == "done"
        assert client.get(f"/sources/{sid}/stream", params=movie).status_code == 200
        client.get("/sources")
        client.events()

    # The share stopped: the saved login is read again, and the index and the stream fail.
    client.post(f"/sources/{sid}/index")
    assert client.get(f"/sources/{sid}/index").json()["state"] == "failed"
    assert client.get(f"/sources/{sid}/stream", params=movie).status_code == 502

    # The copy made before a migration (ADR 0005): one more, empty, migration triggers it.
    folder = tmp_path / "migrations"
    shutil.copytree(MIGRATIONS, folder)
    (folder / f"{len(migrations()) + 1:04d}_canary.sql").write_text("SELECT 1;\n")
    with sqlite3.connect(db) as copy:
        migrate(copy, folder, backup=data / "mediad.db.bak")
    files |= _database_files(data)
    assert "mediad.db.bak" in files

    assert client.delete(f"/sources/{sid}").status_code == 204
    with sqlite3.connect(db) as after:
        assert after.execute("SELECT count(*) FROM source WHERE credential_ref IS NOT NULL").fetchone() == (0,)
    files |= {f"{k} (after removal)": v for k, v in _database_files(data).items()}

    for name, content in files.items():
        _assert_clean(name, content)
    for i, answer in enumerate(client.seen):
        _assert_clean(f"answer {i}", answer)
    # The share itself (wsgidav, cheroot) logs the user name it refused: that is the NAS, not the daemon.
    records = [r for r in caplog.records if not r.name.startswith(("wsgidav", "cheroot"))]
    assert any(r.name.startswith("httpx") for r in records) and any(r.name == "mediad" for r in records)
    for record in records:
        _assert_clean(f"log record {record.name}", f"{record.getMessage()} {record.__dict__!r}")
