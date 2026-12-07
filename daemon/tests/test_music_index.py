"""Audio files in the index and the catalogue: tracks, albums, artists and covers (#371, #372)."""

import asyncio
import os
import sqlite3
from concurrent.futures import ThreadPoolExecutor

import httpx
import pytest
from audio_samples import JPEG, PNG, broken_mp3, flac, mp3
from authed import LOCAL, authed

from mediad.api.app import create_app
from mediad.library import catalogue, images, local, music


def _folder(url):
    return {"kind": "local", "url": url, "name": "Music", "content": "mixed"}


def _tracks(db_path):
    with sqlite3.connect(db_path) as db:
        return db.execute(
            "SELECT t.title, ar.name, al.title, aa.name, t.number, t.disc, al.year, m.path FROM track t "
            "JOIN media m ON m.id = t.media_id LEFT JOIN artist ar ON ar.id = t.artist_id "
            "LEFT JOIN album al ON al.id = t.album_id LEFT JOIN artist aa ON aa.id = al.artist_id ORDER BY m.path"
        ).fetchall()


def _index(client, source):
    client.post(f"/sources/{source}/index")
    return client.get(f"/sources/{source}/index").json()


@pytest.fixture
def library(tmp_path):
    root = tmp_path / "Musique"
    (root / "Björk" / "Homogenic").mkdir(parents=True)
    tags = {"TIT2": "Jóga", "TPE1": "Björk", "TALB": "Homogenic", "TRCK": "3/12", "TYER": "1997", "TCON": "Pop"}
    (root / "Björk" / "Homogenic" / "03 - Joga.mp3").write_bytes(mp3(tags, cover=JPEG))
    (root / "Björk" / "Homogenic" / "04 - Untagged.mp3").write_bytes(mp3())  # the folders say it all
    (root / "Single.flac").write_bytes(flac({"TITLE": "Single", "ARTIST": "Solo"}))
    (root / "Film.2008.mkv").write_bytes(b"x" * 10)
    return root


@pytest.fixture
def client(tmp_path):
    return authed(create_app(LOCAL, db_path=tmp_path / "data" / "mediad.db"))


def test_audio_files_are_indexed_as_tracks_next_to_the_videos(library, client, tmp_path):
    source = client.post("/sources", json=_folder(str(library))).json()["id"]
    progress = client.get(f"/sources/{source}/index").json()
    assert (progress["state"], progress["found"], progress["to_review"]) == ("done", 4, 0)
    assert _tracks(tmp_path / "data" / "mediad.db") == [
        ("Jóga", "Björk", "Homogenic", "Björk", 3, None, 1997, "/Björk/Homogenic/03 - Joga.mp3"),
        ("Untagged", "Björk", "Homogenic", "Björk", 4, None, 1997, "/Björk/Homogenic/04 - Untagged.mp3"),
        ("Single", "Solo", None, None, None, None, None, "/Single.flac"),
    ]
    assert [m["title"] for m in client.get("/movies").json()["items"]] == ["Film"]


def test_the_embedded_cover_is_the_album_cover_in_the_image_cache(library, client, tmp_path):
    client.post("/sources", json=_folder(str(library)))
    with sqlite3.connect(tmp_path / "data" / "mediad.db") as db:
        url, thumb, large, size = db.execute(
            "SELECT i.url, i.thumb_file, i.large_file, i.bytes FROM album a JOIN image i ON i.id = a.cover_image_id"
        ).fetchone()
        genres = db.execute("SELECT g.name FROM album_genre ag JOIN genre g ON g.id = ag.genre_id").fetchall()
    assert url.startswith(images.EMBEDDED) and url.endswith(".jpg")
    assert thumb == large and size == len(JPEG)
    assert (tmp_path / "data" / "cache" / "images" / thumb).read_bytes() == JPEG
    assert genres == [("Pop",)]


def test_a_renamed_changed_or_deleted_file_follows_the_incremental_rules(library, client, tmp_path):
    db_path = tmp_path / "data" / "mediad.db"
    source = client.post("/sources", json=_folder(str(library))).json()["id"]
    with sqlite3.connect(db_path) as db:
        track_id = db.execute("SELECT id FROM track WHERE title = 'Single'").fetchone()[0]

    (library / "Single.flac").rename(library / "Renamed.flac")
    assert _index(client, source)["renamed"] == 1
    with sqlite3.connect(db_path) as db:  # same media row, same track row, tags read again
        assert db.execute("SELECT id, title FROM track WHERE title = 'Single'").fetchone() == (track_id, "Single")

    (library / "Renamed.flac").write_bytes(flac({"TITLE": "Single (edit)", "ARTIST": "Solo", "DATE": "2020"}))
    assert _index(client, source)["modified"] == 1
    assert ("Single (edit)", "Solo") in [t[:2] for t in _tracks(db_path)]

    (library / "Renamed.flac").unlink()
    assert _index(client, source)["deleted"] == 1
    with sqlite3.connect(db_path) as db:
        assert db.execute(
            "SELECT m.status FROM track t JOIN media m ON m.id = t.media_id WHERE t.id = ?", (track_id,)
        ).fetchone() == ("missing",)


def test_a_misspelt_artist_stays_a_second_artist(tmp_path, client):
    """The demo library case "artist misspelled on 3 tracks" (Jahzzar, Servants): never merged by a guess."""
    root = tmp_path / "Demo"
    root.mkdir()
    for i in range(6):
        artist = "Jahzzar" if i < 3 else "Jahzar"
        (root / f"{i:02d}.mp3").write_bytes(mp3({"TIT2": f"T{i}", "TPE1": artist, "TALB": "Demo"}))
    client.post("/sources", json=_folder(str(root)))
    with sqlite3.connect(tmp_path / "data" / "mediad.db") as db:
        assert db.execute("SELECT name FROM artist ORDER BY name").fetchall() == [("Jahzar",), ("Jahzzar",)]
        assert db.execute("SELECT count(*) FROM album").fetchone() == (2,)  # one per album artist


def test_a_broken_file_never_stops_the_index_and_logs_no_path(tmp_path, client, caplog):
    root = tmp_path / "Broken"
    (root / "Some Artist" / "Some Album").mkdir(parents=True)
    (root / "Some Artist" / "Some Album" / "01 - Private Title.mp3").write_bytes(broken_mp3())
    (root / "Some Artist" / "Some Album" / "02 - Noise.flac").write_bytes(b"not a flac")
    source = client.post("/sources", json=_folder(str(root))).json()["id"]
    assert client.get(f"/sources/{source}/index").json()["state"] == "done"
    assert [t[:3] for t in _tracks(tmp_path / "data" / "mediad.db")] == [
        ("Private Title", "Some Artist", "Some Album"),
        ("Noise", "Some Artist", "Some Album"),
    ]
    assert "Private Title" not in caplog.text and "Noise" not in caplog.text


def test_a_locked_track_is_never_overwritten(library, client, tmp_path):
    db_path = tmp_path / "data" / "mediad.db"
    source = client.post("/sources", json=_folder(str(library))).json()["id"]
    with sqlite3.connect(db_path) as db:
        db.execute("UPDATE track SET title = 'Corrected', locked = 1 WHERE title = 'Single'")
    (library / "Single.flac").write_bytes(flac({"TITLE": "Retagged", "ARTIST": "Solo"}))
    _index(client, source)
    assert "Corrected" in [t[0] for t in _tracks(db_path)]


def test_a_webdav_share_is_read_with_ranges(tmp_path, webdav_url):
    album = tmp_path / "My Media" / "Artist" / "Album"  # the folder the fixture shares
    album.mkdir(parents=True)
    (album / "01 - First.flac").write_bytes(flac({"TITLE": "First", "ARTIST": "Artist", "ALBUM": "Album"}, cover=PNG))
    db_path = tmp_path / "data" / "mediad.db"
    client = authed(create_app(LOCAL, db_path=db_path))
    source = client.post("/sources", json={"kind": "webdav", "url": webdav_url, "name": "NAS", "content": "mixed"})
    assert client.get(f"/sources/{source.json()['id']}/index").json()["state"] == "done"
    assert _tracks(db_path) == [("First", "Artist", "Album", "Artist", 1, None, None, "/Artist/Album/01 - First.flac")]
    with sqlite3.connect(db_path) as db:
        assert (
            db.execute("SELECT i.url FROM album a JOIN image i ON i.id = a.cover_image_id")
            .fetchone()[0]
            .endswith(".png")
        )


def test_image_downloads_leave_the_embedded_covers_alone(library, client, tmp_path):
    client.post("/sources", json=_folder(str(library)))
    folder = tmp_path / "data" / "cache" / "images"
    for name in os.listdir(folder):  # evicted: the files are gone
        (folder / name).unlink()
    with sqlite3.connect(tmp_path / "data" / "mediad.db") as db:
        db.execute("UPDATE image SET thumb_file = NULL, large_file = NULL, bytes = 0")

        def never(request):
            raise AssertionError(f"an embedded cover was asked to {request.url.host}")

        with httpx.Client(transport=httpx.MockTransport(never)) as http:
            assert asyncio.run(images.download(db, http, folder, 10**9))


def test_a_file_that_cannot_be_read_now_keeps_its_tags_and_is_read_again(library, client, tmp_path, monkeypatch):
    db_path = tmp_path / "data" / "mediad.db"
    source = client.post("/sources", json=_folder(str(library))).json()["id"]
    (library / "Single.flac").write_bytes(flac({"TITLE": "Single (edit)", "ARTIST": "Solo"}))
    (library / "New.flac").write_bytes(flac({"TITLE": "New tagged", "ARTIST": "Solo"}))
    read_local = music.read_local

    def locked(file):  # as another program holding them open without sharing
        if file.name in ("Single.flac", "New.flac"):
            raise music.ReadFailed("PermissionError")
        return read_local(file)

    monkeypatch.setattr(music, "read_local", locked)
    assert _index(client, source)["state"] == "done"
    titles = [t[0] for t in _tracks(db_path)]
    assert "Single" in titles  # the tags of the last run, not the folder fallback
    assert "New" in titles  # a new file is listed from its name meanwhile

    monkeypatch.setattr(music, "read_local", read_local)
    assert _index(client, source)["modified"] == 0  # unchanged since, and read again all the same
    titles = [t[0] for t in _tracks(db_path)]
    assert "Single (edit)" in titles and "New tagged" in titles


def test_a_file_not_read_then_in_a_skipped_folder_keeps_its_tags(library, client, tmp_path, monkeypatch):
    db_path = tmp_path / "data" / "mediad.db"
    source = client.post("/sources", json=_folder(str(library))).json()["id"]
    joga = library / "Björk" / "Homogenic" / "03 - Joga.mp3"
    joga.write_bytes(mp3({"TIT2": "Jóga (edit)", "TPE1": "Björk", "TALB": "Homogenic", "TRCK": "3"}))
    read_local, walk = music.read_local, local.walk

    def locked(file):
        if file.name == joga.name:
            raise music.ReadFailed("PermissionError")
        return read_local(file)

    def skipping(root, errors=None):  # as a folder of a share that fails its PROPFIND
        yield from (e for e in walk(root, errors) if not e.path.startswith("/Björk/"))
        errors.append("/Björk cannot be read (Permission denied)")

    monkeypatch.setattr(music, "read_local", locked)
    _index(client, source)  # not read now: the tags of the last run are kept
    monkeypatch.setattr(music, "read_local", read_local)
    monkeypatch.setattr(local, "walk", skipping)
    progress = _index(client, source)
    assert (progress["state"], progress["error"]) == ("done", "1 folders skipped")
    assert "Jóga" in [t[0] for t in _tracks(db_path)]  # still not read: never the folder fallback "Joga"

    monkeypatch.setattr(local, "walk", walk)
    _index(client, source)
    assert "Jóga (edit)" in [t[0] for t in _tracks(db_path)]


def test_one_file_that_cannot_be_catalogued_never_blocks_the_others(library, client, tmp_path, monkeypatch):
    write_track = catalogue._write_track

    def failing(db, media_id, path, read, changes):
        if path == "/Single.flac":
            raise OverflowError("Python int too large to convert to SQLite INTEGER")
        write_track(db, media_id, path, read, changes)

    monkeypatch.setattr(catalogue, "_write_track", failing)
    source = client.post("/sources", json=_folder(str(library))).json()["id"]
    assert client.get(f"/sources/{source}/index").json()["state"] == "done"
    titles = [t[0] for t in _tracks(tmp_path / "data" / "mediad.db")]
    assert "Jóga" in titles and "Single" not in titles
    assert [m["title"] for m in client.get("/movies").json()["items"]] == ["Film"]

    monkeypatch.setattr(catalogue, "_write_track", write_track)
    _index(client, source)  # left to the next run
    assert "Single" in [t[0] for t in _tracks(tmp_path / "data" / "mediad.db")]


def test_a_cover_that_cannot_be_saved_never_fails_the_index(library, client, tmp_path, monkeypatch):
    def full(*_):
        raise OSError(28, "No space left on device")

    monkeypatch.setattr(images, "save_embedded", full)
    source = client.post("/sources", json=_folder(str(library))).json()["id"]
    assert client.get(f"/sources/{source}/index").json()["state"] == "done"
    assert "Jóga" in [t[0] for t in _tracks(tmp_path / "data" / "mediad.db")]


def test_a_cover_no_album_takes_leaves_no_file_in_the_cache(tmp_path, client):
    root = tmp_path / "Loose"
    root.mkdir()
    (root / "Loose.mp3").write_bytes(mp3({"TIT2": "Loose"}, cover=PNG))  # no album, no folder
    client.post("/sources", json=_folder(str(root)))
    assert list((tmp_path / "data" / "cache" / "images").iterdir()) == []


def test_runs_saving_the_same_cover_at_the_same_time_all_succeed(tmp_path):
    folder = tmp_path / "images"
    folder.mkdir()
    with ThreadPoolExecutor(4) as pool:
        saved = set(pool.map(lambda _: images.save_embedded(folder, JPEG, ".jpg"), range(200)))
    assert len(saved) == 1
    assert [p.name for p in folder.iterdir()] == [saved.pop().file]  # no `.part` left behind
