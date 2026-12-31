"""The videos of a `source` extension (#463): checked, written to the catalogue, refreshed, removed."""

import asyncio
import socket
import time

import httpx
import pytest
from authed import LOCAL, authed
from extension_package import PNG, pack
from test_progress import _player

from mediad.api.app import create_app
from mediad.db import connect, migrate, migrations, open_database
from mediad.library import extension_videos, images

SOURCE = "org.dvl.test.source"
PERMISSIONS = ["library.add", "network:videos.example.org", "storage"]


def _video(id_: str = "one", **changes) -> dict:
    url = f"https://videos.example.org/{id_}.mp4"
    return {"id": id_, "title": f"Video {id_}", "url": url, "license": "CC0", "author": "Someone"} | changes


def _listing(*pages: dict) -> list:
    answers = iter(pages)

    async def ask(params: dict) -> dict:
        return next(answers)

    return asyncio.run(extension_videos.listing(ask, SOURCE, PERMISSIONS, lambda found: None))


@pytest.mark.parametrize(
    "url",
    [
        "http://videos.example.org/a.mp4",  # not https
        "https://other.example.org/a.mp4",  # a host that was not accepted
        "https://videos.example.org.evil.org/a.mp4",
        "https://videos.example.org@evil.org/a.mp4",
        "https://videos.example.org\\@evil.org/a.mp4",
        "https://user@videos.example.org/a.mp4",
        "https://videos.example.org:8443/a.mp4",
        "https://videos.example.org/a b.mp4",
        "https://videos.example.org/a\n.mp4",
        "file:///etc/passwd",
        "//videos.example.org/a.mp4",
    ],
)
def test_an_address_that_was_not_accepted_is_skipped(url):
    for field in ("url", "poster"):
        found = _listing({"videos": [_video("bad", **{field: url}), _video("good")], "next_cursor": None})
        assert [v.id for v in found] == ["good"]


@pytest.mark.parametrize(
    "changes",
    [{"license": ""}, {"author": None}, {"title": "a‮b"}, {"age_rating": 7}, {"year": "2008"}, {"extra": 1}],
)
def test_an_invalid_video_is_skipped_and_the_others_kept(changes):
    found = _listing({"videos": [_video("bad", **changes), "not a video", _video("good")], "next_cursor": None})
    assert [v.id for v in found] == ["good"]


def test_pages_are_followed_and_an_id_is_kept_once():
    found = _listing(
        {"videos": [_video("a")], "next_cursor": "2"}, {"videos": [_video("a"), _video("b")], "next_cursor": None}
    )
    assert [v.id for v in found] == ["a", "b"]


def test_a_wrong_page_or_an_endless_listing_is_refused(monkeypatch):
    with pytest.raises(extension_videos.BadListing):
        _listing({"videos": "all", "next_cursor": None})
    monkeypatch.setattr(extension_videos, "MAX_PAGES", 2)
    with pytest.raises(extension_videos.BadListing):
        _listing(*[{"videos": [], "next_cursor": "again"}] * 2)


def _save(db, *videos: dict):
    parsed = [extension_videos.Video.model_validate(v, context={"videos.example.org"}) for v in videos]
    return extension_videos.save(db, 1, parsed)


def test_a_refresh_marks_the_missing_videos_and_keeps_a_correction():
    db = open_database(None)
    db.execute("INSERT INTO source (id, kind, url, name, content) VALUES (1, 'extension', '', 'X', 'movies')")
    assert _save(db, _video("a"), _video("b")).added == 2
    db.execute("UPDATE movie SET title = 'Corrected', locked = 1 WHERE title = 'Video a'")
    changes = _save(db, _video("a", license="CC BY", title="Renamed"))
    assert (changes.added, changes.modified, changes.deleted) == (0, 1, 1)
    rows = db.execute("SELECT m.path, m.status, m.license, v.title FROM media m JOIN movie v ON v.media_id = m.id")
    assert sorted(rows) == [("a", "ok", "CC BY", "Corrected"), ("b", "missing", "CC0", "Video b")]
    assert _save(db, _video("a"), _video("b")).modified == 2  # "b" is back, with the same row
    assert db.execute("SELECT count(*) FROM media").fetchone() == (2,)


def test_the_migration_keeps_the_sources_and_their_media(tmp_path):
    before = tmp_path / "before"
    before.mkdir()
    for path in migrations()[:14]:
        (before / path.name).write_bytes(path.read_bytes())
    db = connect(str(tmp_path / "old.db"))
    migrate(db, before)
    db.execute("INSERT INTO source (id, kind, url, name, content) VALUES (7, 'webdav', 'http://nas', 'N', 'mixed')")
    db.execute("INSERT INTO media (source_id, path, size, added_at) VALUES (7, '/a.mkv', 1, 'now')")
    migrate(db)
    assert db.execute("SELECT id, kind, extension_id FROM source").fetchall() == [(7, "webdav", None)]
    assert db.execute("SELECT source_id, path, url FROM media").fetchall() == [(7, "/a.mkv", None)]


def test_a_poster_is_never_fetched_from_a_private_address(tmp_path, monkeypatch):
    monkeypatch.setattr(socket, "getaddrinfo", lambda *a, **k: [(2, 1, 6, "", ("192.168.1.10", 443))])
    asked = []
    transport = httpx.MockTransport(lambda request: asked.append(request) or httpx.Response(200))
    with httpx.Client(transport=transport) as http:
        assert images._fetch_sizes(http, "https://videos.example.org/p.png", tmp_path, False) == [None, None]
    assert asked == []


def test_a_poster_host_that_is_down_does_not_stop_the_others(tmp_path, monkeypatch):
    monkeypatch.setattr(socket, "getaddrinfo", lambda *a, **k: [(2, 1, 6, "", ("93.184.216.34", 443))])

    def answer(request: httpx.Request) -> httpx.Response:
        if request.url.host == "down.example.org":
            return httpx.Response(503)
        return httpx.Response(200, content=PNG, headers={"content-type": "image/png"})

    db = open_database(None)
    images.link(db, "https://up.example.org/original/p.png")
    images.link(db, "https://down.example.org/p.png")
    db.execute("UPDATE image SET last_used_at = '9999' WHERE url LIKE 'https://down%'")  # asked first
    with httpx.Client(transport=httpx.MockTransport(answer)) as http:
        assert asyncio.run(images.download(db, http, tmp_path, 10**6)) is True
    rows = db.execute("SELECT bytes, fetched_at FROM image ORDER BY url DESC").fetchall()
    # One file for both sizes, counted once; without a date: the 6 months of TMDB are not about it (ADR 0011).
    assert rows == [(len(PNG), None), (0, None)]


def _wait(client, source_id: str, state: str) -> dict:
    for _ in range(300):
        progress = client.get(f"/sources/{source_id}/index").json()
        if progress["state"] == state:
            return progress
        time.sleep(0.05)
    raise AssertionError(progress)


def test_the_videos_of_a_running_extension_are_in_the_library_until_it_is_removed(tmp_path, deno, monkeypatch):
    real = socket.getaddrinfo

    def resolve(host, *args, **kwargs):
        public = [(2, 1, 6, "", ("93.184.216.34", 443))]
        return public if host == "videos.example.org" else real(host, *args, **kwargs)

    monkeypatch.setattr(socket, "getaddrinfo", resolve)
    poster = httpx.MockTransport(lambda r: httpx.Response(200, content=PNG, headers={"content-type": "image/png"}))
    app = create_app(LOCAL, db_path=tmp_path / "data" / "mediad.db", deno=deno, tmdb_transport=poster)
    with authed(app) as client:
        with pack(tmp_path, "source").open("rb") as package:
            installed = client.post(
                "/extensions",
                files={"package": ("source.dvlx", package, "application/zip")},
                data={"permissions": PERMISSIONS},
            )
        assert installed.status_code == 201, installed.text
        [source] = client.get("/sources").json()
        assert (source["kind"], source["name"], source["url"]) == ("extension", "Test source", "")
        first = _wait(client, source["id"], "done")  # the first listing starts by itself
        assert (first["found"], first["added"]) == (2, 2)

        movies = client.get("/movies").json()["items"]
        assert [(m["title"], m["stream_url"]) for m in movies] == [
            ("Video one", "https://videos.example.org/one.mp4"),
            ("Video two", "https://videos.example.org/two.mp4"),
        ]
        detail = client.get(f"/movies/{movies[0]['id']}").json()
        assert (detail["license"], detail["author"], detail["extension"]) == (
            "CC BY 4.0",
            "Blender Foundation",
            "Test source",
        )
        assert (detail["year"], detail["runtime_ms"], detail["overview"]) == (2008, 596000, "A rabbit.")
        for _ in range(100):  # the poster is downloaded after the listing
            if client.get(detail["poster_large"]).status_code == 200:
                break
            time.sleep(0.05)
        assert client.get(detail["poster_large"]).content == PNG
        assert client.get(f"/sources/{source['id']}/stream?path=one").status_code == 404
        assert client.delete(f"/sources/{source['id']}").status_code == 409

        assert client.post("/profiles/1/activate").status_code == 200  # it resumes like any other movie
        with _player(client) as player:
            player.start(movies[0]["media_id"], 596_000)
            player.pause(45_000)
            assert client.get(f"/movies/{movies[0]['id']}").json()["progress"]["resume_position_ms"] == 45_000
            player.stop(590_000)
        assert client.get(f"/movies/{movies[0]['id']}").json()["progress"]["watched"]

        assert client.post(f"/sources/{source['id']}/index").status_code == 202
        assert _wait(client, source["id"], "done")["deleted"] == 1
        assert [m["title"] for m in client.get("/movies").json()["items"]] == ["Video one"]

        client.post(f"/sources/{source['id']}/index")  # the third listing fails: nothing is removed
        assert "source.list" in _wait(client, source["id"], "failed")["error"]
        assert client.get("/movies").json()["total"] == 1

        client.post(f"/extensions/{SOURCE}/stop")  # a stopped extension: its films stay
        client.post(f"/sources/{source['id']}/index")
        assert "not running" in _wait(client, source["id"], "failed")["error"]
        assert client.get("/movies").json()["total"] == 1

        assert client.delete(f"/extensions/{SOURCE}").status_code == 204
        assert client.get("/sources").json() == [] and client.get("/movies").json()["total"] == 0
