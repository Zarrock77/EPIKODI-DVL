import os
from pathlib import Path

import pytest
from authed import LOCAL, authed, bearer
from fastapi.testclient import TestClient

from mediad.api.app import create_app

BLOB = os.urandom(200_000)
PATH = "/Séries/Some Show/some.show.S01E02.mkv"  # accents and a space, as a scan returns it


@pytest.fixture
def folder(tmp_path):
    root = tmp_path / "Vidéos"
    (root / "Séries" / "Some Show").mkdir(parents=True)
    (root / "Séries" / "Some Show" / "some.show.S01E02.mkv").write_bytes(BLOB)
    return root


@pytest.fixture
def client(folder):
    client = authed(create_app(LOCAL))
    body = {"kind": "local", "url": str(folder), "name": "Vidéos", "content": "series"}
    client.sid = client.post("/sources", json=body).json()["id"]
    return client


def get(client, path=PATH, **headers):
    return client.get(f"/sources/{client.sid}/stream", params={"path": path}, headers=headers)


def test_the_whole_file_is_served_with_ranges_announced(client):
    response = get(client)
    assert response.status_code == 200
    assert response.content == BLOB
    assert response.headers["content-length"] == str(len(BLOB))
    assert response.headers["accept-ranges"] == "bytes"


def test_a_range_is_the_exact_slice(client):
    response = get(client, range="bytes=1000-1999")
    assert response.status_code == 206
    assert response.content == BLOB[1000:2000]
    assert response.headers["content-range"] == f"bytes 1000-1999/{len(BLOB)}"
    assert response.headers["content-length"] == "1000"
    tail = get(client, range="bytes=-100")
    assert tail.status_code == 206 and tail.content == BLOB[-100:]


def test_a_range_past_the_end_is_a_416(client):
    assert get(client, range=f"bytes={len(BLOB)}-{len(BLOB) + 10}").status_code == 416


@pytest.mark.parametrize("path", ["/../Vidéos/x.mkv", "/Séries/../../secret.mkv", "/%2e%2e/secret.mkv", "/C:/x.mkv"])
def test_a_path_that_leaves_the_root_is_refused(client, folder, path):
    (folder.parent / "secret.mkv").write_bytes(b"secret")
    response = get(client, path)
    assert response.status_code in (400, 404)
    assert b"secret" not in response.content


def test_a_link_that_leaves_the_root_is_not_served(client, folder):
    secret = folder.parent / "secret.mkv"
    secret.write_bytes(b"secret")
    try:
        (folder / "link.mkv").symlink_to(secret)
    except OSError:
        pytest.skip("this account cannot create symbolic links (Windows without developer mode)")
    assert get(client, "/link.mkv").status_code == 404


def test_an_unknown_source_or_a_missing_file_is_a_404(client):
    assert client.get("/sources/nope/stream", params={"path": PATH}).status_code == 404
    assert get(client, "/Séries/gone.mkv").status_code == 404
    assert get(client, "/Séries").status_code == 404  # a folder is not a file


def test_an_unreadable_file_is_a_502_and_its_path_is_never_shown(client, folder, monkeypatch, caplog):
    caplog.set_level("INFO", logger="mediad")
    opened = Path.open

    def refused(self, *args, **kwargs):  # file permissions cannot be taken away the same way on Windows
        if self.name == "some.show.S01E02.mkv":
            raise PermissionError(13, "Permission denied", str(self))
        return opened(self, *args, **kwargs)

    monkeypatch.setattr(Path, "open", refused)
    response = get(client)
    assert response.status_code == 502
    assert "stream" in caplog.text
    for secret in (str(folder), "Vidéos", "some.show"):
        assert secret not in response.text
        assert secret not in caplog.text


def test_a_device_token_may_stream_and_no_token_is_a_401(client):
    code = client.post("/pairing").json()["code"]
    token = client.post("/pair", json={"code": code, "device_name": "Phone"}).json()["token"]
    anon = TestClient(client.app)
    assert anon.get(f"/sources/{client.sid}/stream", params={"path": PATH}, headers=bearer(token)).status_code == 200
    assert anon.get(f"/sources/{client.sid}/stream", params={"path": PATH}).status_code == 401


def test_the_key_and_the_database_are_never_served_from_a_source_that_holds_the_data_folder(tmp_path):
    data = tmp_path / ".mediad"
    data.mkdir()
    client = authed(create_app(LOCAL, db_path=data / "mediad.db"))
    (data / "mediad.db.bak").write_bytes(b"an older copy of the database")
    (data / "notes.txt").write_bytes(b"any other file")
    body = {"kind": "local", "url": str(tmp_path), "name": "Home", "content": "mixed"}
    sid = client.post("/sources", json=body).json()["id"]
    code = client.post("/pairing").json()["code"]
    phone = bearer(client.post("/pair", json={"code": code, "device_name": "Phone"}).json()["token"])

    def status(name: str) -> int:
        return client.get(f"/sources/{sid}/stream", params={"path": f"/.mediad/{name}"}, headers=phone).status_code

    assert (data / "secret.key").is_file()
    for name in ("secret.key", "mediad.db", "mediad.db.bak"):
        assert status(name) == 404, name
    assert status("notes.txt") == 200  # only the key and the database files are kept back
