"""Share logins encrypted with the key of the data folder (ADR 0008, #367)."""

import os
import sqlite3
import sys
from concurrent.futures import ThreadPoolExecutor

import pytest
from authed import LOCAL, authed, webdav
from cryptography.fernet import Fernet
from pydantic import SecretStr

from mediad.api.app import LOGIN_LOST, create_app
from mediad.library.credentials import KEY_FILE, Credentials, KeyFileError, Login, LoginUnreadable, load_key

USER, PASSWORD = "nas-user", "nas-password"


@pytest.fixture
def share(tmp_path, webdav_server):
    """A real WebDAV share that only answers the login USER / PASSWORD, holding one movie."""
    library = tmp_path / "share"
    library.mkdir()
    (library / "Big.Buck.Bunny.2008.mkv").write_bytes(b"x" * 10)
    with webdav_server(tmp_path, {USER: PASSWORD}) as url:
        yield f"{url}/share"


def _credential_ref(db_path):
    with sqlite3.connect(db_path) as db:
        return db.execute("SELECT credential_ref FROM source").fetchone()[0]


def test_the_key_is_created_once_and_kept(tmp_path):
    key = load_key(tmp_path)
    assert load_key(tmp_path) == key
    assert (tmp_path / KEY_FILE).read_bytes() == key
    if sys.platform != "win32":  # Windows: the file takes the ACL of the user's profile folder
        assert (tmp_path / KEY_FILE).stat().st_mode & 0o777 == 0o600


def test_daemons_starting_together_all_read_the_same_whole_key(tmp_path):
    for round_ in range(50):
        folder = tmp_path / str(round_)
        folder.mkdir()
        with ThreadPoolExecutor(4) as pool:
            keys = set(pool.map(load_key, [folder] * 4))
        assert len(keys) == 1
        assert [p.name for p in folder.iterdir()] == [KEY_FILE]  # no temporary file left behind


def test_a_first_start_stopped_half_way_leaves_no_key_and_the_next_start_creates_one(tmp_path, monkeypatch):
    def stopped(*_):
        raise KeyboardInterrupt  # killed after the write, before the key is linked in place

    monkeypatch.setattr(os, "link", stopped)
    with pytest.raises(KeyboardInterrupt):
        load_key(tmp_path)
    monkeypatch.undo()
    assert not (tmp_path / KEY_FILE).exists()
    (tmp_path / ".secret-left.tmp").write_bytes(b"half")  # what a hard kill at that point leaves
    Fernet(load_key(tmp_path))


def test_a_damaged_key_file_stops_the_daemon_and_is_not_replaced(tmp_path):
    (tmp_path / KEY_FILE).write_bytes(b"not a key")
    with pytest.raises(KeyFileError, match=KEY_FILE):
        load_key(tmp_path)
    with pytest.raises(KeyFileError):
        create_app(LOCAL, db_path=tmp_path / "mediad.db")
    assert (tmp_path / KEY_FILE).read_bytes() == b"not a key"


def test_a_login_comes_back_from_its_ref_and_only_with_its_key():
    credentials = Credentials(load_key(None))
    ref = credentials.encrypt(Login("björk", SecretStr("p@ss wörd")))
    assert ref.startswith("fernet:")
    assert "björk" not in ref and "p@ss" not in ref
    assert credentials.decrypt(ref).httpx_auth() == ("björk", "p@ss wörd")

    other = Credentials(load_key(None))
    for bad in (ref, "fernet:garbage", "keyring:1", ref[:-4]):
        with pytest.raises(LoginUnreadable) as caught:
            other.decrypt(bad)
        assert ref.removeprefix("fernet:")[:20] not in str(caught.value)


def test_a_login_never_shows_its_password():
    login = Login("me", SecretStr("hunter2"))
    assert "hunter2" not in repr(login) and "hunter2" not in str(login)


def test_a_share_added_before_a_restart_still_scans_after_it(tmp_path, share):
    db = tmp_path / "mediad.db"
    first = authed(create_app(LOCAL, db_path=db))
    sid = first.post("/sources", json=webdav(share, username=USER, password=PASSWORD)).json()["id"]
    assert first.get(f"/sources/{sid}/index").json()["state"] == "done"
    assert _credential_ref(db).startswith("fernet:")

    restarted = authed(create_app(LOCAL, db_path=db))
    restarted.post(f"/sources/{sid}/index")  # the answer is sent before the index runs
    progress = restarted.get(f"/sources/{sid}/index").json()
    assert (progress["state"], progress["found"], progress["error"]) == ("done", 1, None)
    stream = restarted.get(f"/sources/{sid}/stream", params={"path": "/Big.Buck.Bunny.2008.mkv"})
    assert (stream.status_code, stream.content) == (200, b"x" * 10)


def test_a_wrong_password_is_refused_by_the_share(share):
    client = authed(create_app(LOCAL))
    response = client.post("/sources", json=webdav(share, username=USER, password="wrong"))
    assert response.status_code == 502 and response.json()["code"] == "share_login_refused"
    assert client.get("/sources").json() == []  # checked before it is saved (#363)


def test_a_login_the_key_cannot_read_fails_the_share_only(tmp_path, share):
    db = tmp_path / "mediad.db"
    client = authed(create_app(LOCAL, db_path=db))
    sid = client.post("/sources", json=webdav(share, username=USER, password=PASSWORD)).json()["id"]
    os.remove(tmp_path / KEY_FILE)  # the database moved to a machine without its key

    moved = authed(create_app(LOCAL, db_path=db))
    moved.post(f"/sources/{sid}/index")
    progress = moved.get(f"/sources/{sid}/index").json()
    assert (progress["state"], progress["error"]) == ("failed", LOGIN_LOST)
    stream = moved.get(f"/sources/{sid}/stream", params={"path": "/Big.Buck.Bunny.2008.mkv"})
    assert stream.status_code == 502
    assert stream.json() == {"detail": LOGIN_LOST, "code": "source_unreachable"}
    # The rest of the daemon works, and the share works again once added with its login.
    assert [s["id"] for s in moved.get("/sources").json()] == [sid]
    again = moved.post("/sources", json=webdav(share, username=USER, password=PASSWORD)).json()["id"]
    assert moved.get(f"/sources/{again}/index").json()["state"] == "done"


def test_a_source_without_a_login_stores_no_ref(tmp_path):
    db = tmp_path / "mediad.db"
    authed(create_app(LOCAL, db_path=db)).post("/sources", json={**webdav(""), "kind": "local", "url": str(tmp_path)})
    assert _credential_ref(db) is None
