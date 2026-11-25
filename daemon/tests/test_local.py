import json
import os
from pathlib import Path

import pytest
from authed import LOCAL, authed

from mediad.api.app import create_app
from mediad.library import local


def _folder(url, name="Vidéos"):
    return {"kind": "local", "url": url, "name": name, "content": "mixed"}


@pytest.fixture
def library(tmp_path):
    """A folder with accents in its own path, two videos and a file that is not one."""
    root = tmp_path / "Vidéos"
    (root / "Films").mkdir(parents=True)
    (root / "Films" / "Big.Buck.Bunny.2008.mkv").write_bytes(b"x" * 100_000)  # over 64 KB: two ranges
    (root / "Séries" / "Some Show").mkdir(parents=True)
    (root / "Séries" / "Some Show" / "some.show.S01E02.mkv").write_bytes(b"y" * 20)
    (root / "Films" / "notes.txt").write_text("not a video")
    return root


def _progress(client, source):
    client.post(f"/sources/{source}/index")
    body = client.get(f"/sources/{source}/index").json()
    return body["state"], body["added"], body["modified"], body["deleted"], body["renamed"], body["error"]


def test_a_local_folder_is_indexed_when_added_then_follows_its_changes(library):
    client = authed(create_app(LOCAL))
    source = client.post("/sources", json=_folder(str(library))).json()["id"]
    first = client.get(f"/sources/{source}/index").json()
    assert (first["state"], first["added"]) == ("done", 2)

    (library / "Films" / "Big.Buck.Bunny.2008.mkv").write_bytes(b"z" * 100_001)
    assert _progress(client, source) == ("done", 0, 1, 0, 0, None)

    (library / "Séries" / "Some Show" / "some.show.S01E02.mkv").rename(library / "Séries" / "renamed.S01E02.mkv")
    assert _progress(client, source) == ("done", 0, 0, 0, 1, None)

    (library / "Films" / "Big.Buck.Bunny.2008.mkv").unlink()
    assert _progress(client, source) == ("done", 0, 0, 1, 0, None)


def test_the_scan_route_lists_the_videos_of_a_local_folder(library):
    client = authed(create_app(LOCAL))
    source = client.post("/sources", json=_folder(str(library))).json()["id"]
    body = client.post(f"/sources/{source}/scan").json()
    assert sorted(i["path"] for i in body["items"]) == [
        "/Films/Big.Buck.Bunny.2008.mkv",
        "/Séries/Some Show/some.show.S01E02.mkv",
    ]


def test_an_unreadable_sub_folder_is_skipped_reported_and_nothing_is_marked_missing(library, monkeypatch):
    client = authed(create_app(LOCAL))
    source = client.post("/sources", json=_folder(str(library))).json()["id"]
    scandir = os.scandir

    def refused(path):  # permissions cannot be taken away the same way on Windows and Linux
        if Path(path).name == "Films":
            raise PermissionError(13, "Permission denied")
        return scandir(path)

    monkeypatch.setattr(local.os, "scandir", refused)
    assert _progress(client, source) == ("done", 0, 0, 0, 0, "1 folders skipped")
    errors = []
    list(local.walk(str(library), errors))
    assert errors == ["/Films cannot be read (Permission denied)"]  # relative: the machine path stays out


def test_an_unreadable_root_fails_the_index(library, monkeypatch):
    client = authed(create_app(LOCAL))
    source = client.post("/sources", json=_folder(str(library))).json()["id"]
    monkeypatch.setattr(local.os, "scandir", lambda path: (_ for _ in ()).throw(PermissionError(13, "denied")))
    assert _progress(client, source)[0] == "failed"


def _link(link: Path, target: Path) -> None:
    try:
        link.symlink_to(target, target_is_directory=target.is_dir())
    except OSError:
        pytest.skip("this account cannot create symbolic links (Windows without developer mode)")


def test_a_link_that_leaves_the_root_is_never_followed(library, tmp_path):
    outside = tmp_path / "Private"
    outside.mkdir()
    (outside / "secret.2001.mkv").write_bytes(b"s")
    _link(library / "escape", outside)
    _link(library / "Films" / "secret.mkv", outside / "secret.2001.mkv")
    _link(library / "loop", library)  # inside the root, but already walked

    paths = [e.path for e in local.walk(str(library))]

    assert sorted(paths) == [
        "/Films/Big.Buck.Bunny.2008.mkv",
        "/Films/notes.txt",
        "/Séries/Some Show/some.show.S01E02.mkv",
    ]


def test_the_local_fingerprint_reads_both_ends_and_ignores_empty_files(library):
    entry = next(e for e in local.walk(str(library)) if e.path.endswith(".mkv") and e.size == 100_000)
    assert local.fingerprint(str(library), entry) == local.fingerprint(str(library), entry) is not None
    (library / "empty.mkv").write_bytes(b"")
    empty = next(e for e in local.walk(str(library)) if e.path == "/empty.mkv")
    assert local.fingerprint(str(library), empty) is None


def test_the_folder_is_saved_with_the_spelling_of_this_system(library):
    client = authed(create_app(LOCAL))
    # Forward slashes and a trailing one: on Windows the path is saved with backslashes and its drive.
    saved = client.post("/sources", json=_folder(library.as_posix() + "/")).json()
    assert saved["url"] == str(library)
    assert Path(saved["url"]).is_absolute()


@pytest.mark.parametrize("url", ["Films", "./Films", "C:Films", "Vidéos/Films"])
def test_a_relative_folder_is_refused(url):
    client = authed(create_app(LOCAL))
    assert client.post("/sources", json=_folder(url)).status_code == 422
    assert client.get("/sources").json() == []


def test_a_missing_folder_or_a_file_is_refused(library):
    client = authed(create_app(LOCAL))
    assert client.post("/sources", json=_folder(str(library / "nope"))).status_code == 422
    response = client.post("/sources", json=_folder(str(library / "Films" / "notes.txt")))
    assert response.status_code == 422
    for spelling in (str(library), json.dumps(str(library))[1:-1]):  # JSON doubles a Windows backslash
        assert spelling not in response.text


def test_a_refused_source_never_echoes_its_password(library):
    client = authed(create_app(LOCAL))
    refused = client.post("/sources", json=_folder(str(library)) | {"password": "s3cret-pw"})
    assert (refused.status_code, refused.json()["detail"]) == (422, "a local folder takes no login")
    incomplete = client.post("/sources", json={"kind": "webdav", "url": "http://nas/m", "password": "s3cret-pw"})
    assert incomplete.status_code == 422  # no name or content: the generic validation answer
    for response in (refused, incomplete):
        assert "s3cret-pw" not in response.text


@pytest.mark.parametrize(
    ("error", "status"),
    [(FileNotFoundError(2, "gone"), 404), (OSError(21, "The device is not ready"), 403)],
)
def test_an_empty_or_disconnected_drive_is_reported_without_its_path(monkeypatch, library, error, status):
    def failing(folder):
        raise error

    monkeypatch.setattr(local, "subfolders", failing)
    response = authed(create_app(LOCAL)).get("/folders", params={"path": str(library)})
    assert response.status_code == status
    assert str(library) not in response.text


def test_the_folder_listing_shows_folders_only(library):
    client = authed(create_app(LOCAL))
    body = client.get("/folders", params={"path": str(library)}).json()
    assert body == {
        "path": str(library),
        "parent": str(library.parent),
        "folders": [
            {"name": "Films", "path": str(library / "Films")},
            {"name": "Séries", "path": str(library / "Séries")},
        ],
    }
    assert client.get("/folders", params={"path": str(library / "Films")}).json()["folders"] == []  # no notes.txt


def test_the_folder_listing_starts_at_the_roots_and_a_root_has_no_parent():
    client = authed(create_app(LOCAL))
    roots = client.get("/folders").json()
    assert roots["path"] is None and roots["parent"] is None and roots["folders"]
    first = roots["folders"][0]["path"]
    assert client.get("/folders", params={"path": first}).json()["parent"] is None


def test_the_folder_listing_refuses_a_relative_missing_or_file_path(library):
    client = authed(create_app(LOCAL))
    assert client.get("/folders", params={"path": "Films"}).status_code == 400
    assert client.get("/folders", params={"path": str(library / "nope")}).status_code == 404
    assert client.get("/folders", params={"path": str(library / "Films" / "notes.txt")}).status_code == 404
