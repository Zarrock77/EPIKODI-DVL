from authed import LOCAL, authed
from dav_mock import flat_share, share_with_forbidden_folder

from mediad.api.app import create_app
from mediad.db import open_database
from mediad.library.index import Changes, apply_scan
from mediad.library.webdav import Entry


def _file(path, size=1, mtime="t1", fingerprint=None):
    return Entry(path=path, is_dir=False, size=size, mtime=mtime, fingerprint=fingerprint)


def _rows(db):
    return dict(db.execute("SELECT path, status FROM media ORDER BY path"))


def test_first_scan_indexes_every_file():
    db = open_database(None)
    assert apply_scan(db, "s", [_file("/a.mkv"), _file("/b.mkv")]) == Changes(added=2)
    assert _rows(db) == {"/a.mkv": "ok", "/b.mkv": "ok"}


def test_unchanged_files_are_not_touched():
    db = open_database(None)
    apply_scan(db, "s", [_file("/a.mkv")])
    assert apply_scan(db, "s", [_file("/a.mkv")]) == Changes()


def test_modified_file_is_detected_by_size_or_date():
    db = open_database(None)
    apply_scan(db, "s", [_file("/a.mkv"), _file("/b.mkv")])
    changes = apply_scan(db, "s", [_file("/a.mkv", size=2), _file("/b.mkv", mtime="t2")])
    assert changes == Changes(modified=2)


def test_deleted_file_is_marked_missing_then_back_counts_as_added():
    db = open_database(None)
    apply_scan(db, "s", [_file("/a.mkv"), _file("/b.mkv")])
    assert apply_scan(db, "s", [_file("/a.mkv")]) == Changes(deleted=1)
    assert _rows(db) == {"/a.mkv": "ok", "/b.mkv": "missing"}
    assert apply_scan(db, "s", [_file("/a.mkv"), _file("/b.mkv")]) == Changes(added=1)
    assert _rows(db)["/b.mkv"] == "ok"


def test_renamed_file_without_fingerprint_is_one_deletion_and_one_addition():
    db = open_database(None)
    apply_scan(db, "s", [_file("/a.mkv")])
    assert apply_scan(db, "s", [_file("/b.mkv")]) == Changes(added=1, deleted=1)
    assert _rows(db) == {"/a.mkv": "missing", "/b.mkv": "ok"}


def test_renamed_file_with_the_same_fingerprint_keeps_its_row():
    db = open_database(None)
    apply_scan(db, "s", [_file("/a.mkv", fingerprint="f1"), _file("/c.mkv", fingerprint="f2")])
    before = db.execute("SELECT id FROM media WHERE path = '/a.mkv'").fetchone()
    assert apply_scan(db, "s", [_file("/b.mkv", fingerprint="f1"), _file("/c.mkv")]) == Changes(renamed=1)
    assert db.execute("SELECT id FROM media WHERE path = '/b.mkv'").fetchone() == before
    assert _rows(db) == {"/b.mkv": "ok", "/c.mkv": "ok"}


def test_two_identical_files_renamed_together_are_matched_one_to_one():
    db = open_database(None)
    apply_scan(db, "s", [_file("/a.mkv", fingerprint="f"), _file("/b.mkv", fingerprint="f")])
    assert apply_scan(db, "s", [_file("/c.mkv", fingerprint="f"), _file("/d.mkv", fingerprint="f")]) == Changes(
        renamed=2
    )
    assert _rows(db) == {"/c.mkv": "ok", "/d.mkv": "ok"}


def test_a_different_file_with_a_new_name_is_an_addition_not_a_rename():
    db = open_database(None)
    apply_scan(db, "s", [_file("/a.mkv", fingerprint="f1")])
    assert apply_scan(db, "s", [_file("/b.mkv", fingerprint="f2")]) == Changes(added=1, deleted=1)


def test_rename_of_a_missing_file_is_followed_and_an_incomplete_walk_does_not_guess():
    db = open_database(None)
    apply_scan(db, "s", [_file("/a.mkv", fingerprint="f"), _file("/private/b.mkv", fingerprint="g")])
    # Folder `private` unread: its file may be anywhere, so the new file is an addition.
    assert apply_scan(
        db, "s", [_file("/a.mkv", fingerprint="f"), _file("/x.mkv", fingerprint="g")], complete=False
    ) == (Changes(added=1))
    apply_scan(db, "s", [_file("/x.mkv", fingerprint="g")])  # complete: a.mkv and private/b.mkv are gone
    assert apply_scan(db, "s", [_file("/y.mkv", fingerprint="f"), _file("/x.mkv", fingerprint="g")]) == Changes(
        renamed=1
    )


def test_fingerprint_is_filled_in_for_an_unchanged_file():
    db = open_database(None)
    apply_scan(db, "s", [_file("/a.mkv")])
    assert apply_scan(db, "s", [_file("/a.mkv", fingerprint="f")]) == Changes()
    assert apply_scan(db, "s", [_file("/b.mkv", fingerprint="f")]) == Changes(renamed=1)


def test_incomplete_walk_marks_nothing_missing():
    db = open_database(None)
    apply_scan(db, "s", [_file("/a.mkv"), _file("/private/b.mkv")])
    assert apply_scan(db, "s", [_file("/a.mkv")], complete=False) == Changes()
    assert _rows(db)["/private/b.mkv"] == "ok"


def test_sources_do_not_see_each_other():
    db = open_database(None)
    apply_scan(db, "s1", [_file("/a.mkv")])
    assert apply_scan(db, "s2", [_file("/a.mkv")]) == Changes(added=1)


def _source(client, url):
    return client.post("/sources", json={"url": url}).json()["id"]


def test_index_route_reports_progress_and_result():
    client = authed(create_app(LOCAL, webdav_transport=flat_share("a.2008.mkv", "b.2009.mkv", "notes.txt")))
    source = _source(client, "http://nas/m")
    assert client.get(f"/sources/{source}/index").json()["state"] == "idle"
    started = client.post(f"/sources/{source}/index")
    assert started.status_code == 202 and started.json()["state"] == "running"
    # The background task has finished when the test client returns.
    assert client.get(f"/sources/{source}/index").json() == {
        "state": "done",
        "found": 2,
        "added": 2,
        "modified": 0,
        "deleted": 0,
        "renamed": 0,
        "to_review": 0,
        "error": None,
        # no TMDB token in this test: nothing is asked, the two movies wait for one
        "enrichment": {"state": "no_token", "matched": 0, "not_found": 0, "left": 2},
    }
    client.post(f"/sources/{source}/index")
    assert client.get(f"/sources/{source}/index").json()["added"] == 0


def test_index_with_a_skipped_folder_says_so():
    client = authed(create_app(LOCAL, webdav_transport=share_with_forbidden_folder()))
    source = _source(client, "http://nas/m")
    client.post(f"/sources/{source}/index")
    body = client.get(f"/sources/{source}/index").json()
    assert body["state"] == "done" and body["error"] == "1 folders skipped"


def test_index_of_an_unreachable_share_fails():
    client = authed(create_app(LOCAL))
    source = _source(client, "http://127.0.0.1:1/m")
    client.post(f"/sources/{source}/index")
    assert client.get(f"/sources/{source}/index").json()["state"] == "failed"


def test_index_of_an_unknown_source_is_404():
    client = authed(create_app(LOCAL))
    assert client.post("/sources/nope/index").status_code == 404
    assert client.get("/sources/nope/index").status_code == 404


def test_index_follows_a_rename_on_a_real_server(webdav_url, tmp_path):
    client = authed(create_app(LOCAL))
    source = _source(client, webdav_url)
    client.post(f"/sources/{source}/index")
    first = client.get(f"/sources/{source}/index").json()
    assert first["added"] == 3 and first["renamed"] == 0
    (tmp_path / "My Media" / "Café 1x03.mkv").rename(tmp_path / "My Media" / "Café renamed 1x03.mkv")
    (tmp_path / "My Media" / "Films" / "Big.Buck.Bunny.2008.1080p.mkv").rename(
        tmp_path / "My Media" / "Films" / "Big.Buck.Bunny.2008.mkv"
    )
    client.post(f"/sources/{source}/index")
    second = client.get(f"/sources/{source}/index").json()
    assert (second["added"], second["deleted"], second["renamed"]) == (0, 0, 2)
