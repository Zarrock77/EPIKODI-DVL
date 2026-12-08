import sqlite3
import threading

import httpx
import pytest
from authed import LOCAL, LOCAL_HEADERS, authed, webdav
from dav_mock import flat_share, share_with_login
from fastapi.testclient import TestClient

from mediad.api.app import create_app


def _media_count(db_path):
    with sqlite3.connect(db_path) as db:
        return db.execute("SELECT COUNT(*) FROM media").fetchone()[0]


def test_a_source_is_still_listed_after_a_restart(tmp_path):
    db = tmp_path / "mediad.db"
    first = authed(create_app(LOCAL, db_path=db, webdav_transport=share_with_login("u", "p")))
    added = first.post("/sources", json=webdav("http://nas/m", username="u", password="p")).json()
    assert added == {
        "id": added["id"],
        "kind": "webdav",
        "url": "http://nas/m",
        "name": "NAS",
        "content": "mixed",
        "last_scan_at": None,
    }

    restarted = authed(create_app(LOCAL, db_path=db))
    assert restarted.get("/sources").json() == first.get("/sources").json()  # indexed since: last_scan_at is set


def test_deleting_a_source_deletes_its_media(tmp_path):
    db = tmp_path / "mediad.db"
    client = authed(create_app(LOCAL, db_path=db, webdav_transport=flat_share("a.2008.mkv", "b.2009.mkv")))
    kept = client.post("/sources", json=webdav("http://nas/m")).json()["id"]
    gone = client.post("/sources", json=webdav("http://nas/m")).json()["id"]
    assert _media_count(db) == 4  # adding a source indexed it

    assert client.delete(f"/sources/{gone}").status_code == 204

    assert _media_count(db) == 2
    assert [s["id"] for s in client.get("/sources").json()] == [kept]
    assert client.delete(f"/sources/{gone}").status_code == 404
    assert client.get(f"/sources/{gone}/index").status_code == 404


def test_a_complete_index_sets_last_scan_at():
    client = authed(create_app(LOCAL, webdav_transport=flat_share("a.2008.mkv")))
    client.post("/sources", json=webdav("http://nas/m"))
    assert client.get("/sources").json()[0]["last_scan_at"].endswith("+00:00")


def test_a_source_being_indexed_cannot_be_deleted():
    checked, walking, release = threading.Event(), threading.Event(), threading.Event()

    def slow_share(request):
        if request.headers["depth"] == "1" and not checked.is_set():  # the check of POST /sources passes
            checked.set()
            return flat_share().handler(request)
        walking.set()
        release.wait(5)
        return httpx.Response(404)

    app = create_app(LOCAL, webdav_transport=httpx.MockTransport(slow_share))
    with TestClient(app, headers=LOCAL_HEADERS) as client:  # one event loop for both threads
        # Adding starts the index; the test client only returns once it is over, hence the thread.
        indexing = threading.Thread(target=client.post, args=("/sources",), kwargs={"json": webdav("http://nas/m")})
        indexing.start()
        assert walking.wait(5)
        source = client.get("/sources").json()[0]["id"]
        assert client.get(f"/sources/{source}/index").json()["state"] == "running"
        assert client.delete(f"/sources/{source}").status_code == 409
        release.set()
        indexing.join(5)
        assert client.delete(f"/sources/{source}").status_code == 204


@pytest.mark.parametrize(
    "body",
    [
        {"url": "http://nas/m"},  # no kind, name or content
        webdav("http://nas/m") | {"kind": "smb"},
        webdav("http://nas/m") | {"content": "music"},
        webdav("http://nas/m") | {"name": ""},
        webdav("http://nas/m") | {"kind": "local", "username": "u"},  # a folder has no login
    ],
)
def test_an_incomplete_or_unknown_source_is_refused(body):
    client = authed(create_app(LOCAL))
    assert client.post("/sources", json=body).status_code == 422
    assert client.get("/sources").json() == []
