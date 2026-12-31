"""TMDB data kept 6 months at most (#514, ADR 0011): refreshed once old, deleted when it could not be.

The daemon's wall clock is a fake one; "restarting" the daemon runs its daily check at once.
"""

import asyncio
import shutil
import sqlite3
import time
from contextlib import closing
from datetime import UTC, datetime, timedelta
from types import SimpleNamespace

import httpx
import pytest
import tmdb_mock
from authed import LOCAL, LOCAL_HEADERS, authed, webdav
from dav_mock import flat_share
from fastapi.testclient import TestClient
from tmdb_mock import FakeTmdb, image_bytes

from mediad import db
from mediad.api.app import create_app
from mediad.library import enrich, images, tmdb
from mediad.library.catalogue import update_catalogue
from mediad.library.freshness import KEEP_AT_MOST, REFRESH_AFTER, stamp
from mediad.library.index import apply_scan
from mediad.library.webdav import Entry

FILES = ("Films/Alien (1979).mkv", "Series/Show/Season 1/Show.S01E01.First Look.mkv")
START = datetime(2027, 1, 1, tzinfo=UTC)
PROJECT_START = "2026-10-19T00:00:00+00:00"  # the date migration 0014 gives to what has none


class Clock:
    """The wall clock of the daemon, moved by the tests."""

    def __init__(self) -> None:
        self.now = START

    def __call__(self) -> datetime:
        return self.now


def _app(tmp_path, fake, clock, token="token"):
    return create_app(LOCAL, tmdb_token=token, webdav_transport=flat_share(*FILES), tmdb_transport=fake.transport,
                      db_path=tmp_path / "mediad.db", wall_clock=clock)  # fmt: skip


def _first_run(tmp_path, fake, clock):
    """The source added (indexed, enriched, its images downloaded) at START, and a film watched half way."""
    client = authed(_app(tmp_path, fake, clock))
    source = client.post("/sources", json=webdav("http://nas/m")).json()["id"]
    media_id = _alien(client)["media_id"]
    client.post("/profiles/1/activate")
    with closing(sqlite3.connect(tmp_path / "mediad.db")) as conn, conn:
        conn.execute(
            "INSERT INTO progress (profile_id, media_id, position_ms, duration_ms, watched, updated_at) "
            "VALUES (1, ?, 60000, 600000, 0, '2027-01-01T20:00:00+00:00')",
            (media_id,),
        )
    return source, media_id


def _restarted(tmp_path, fake, clock, token="token"):
    """The daemon started again: its lifespan runs the daily check of the TMDB data at once."""
    return TestClient(_app(tmp_path, fake, clock, token), headers=LOCAL_HEADERS)


def _until(check, timeout=10.0):
    deadline = time.monotonic() + timeout
    while not check():
        assert time.monotonic() < deadline, "the daily check did not get there"
        time.sleep(0.05)


def _enrichment(client, source):
    return client.get(f"/sources/{source}/index").json()["enrichment"]["state"]


def _alien(client):
    movie = next(m for m in client.get("/movies").json()["items"] if m["year"] == 1979)
    return client.get(f"/movies/{movie['id']}").json()


def _show(client):
    show = client.get(f"/series/{client.get('/series').json()['items'][0]['id']}").json()
    return show, client.get(f"/seasons/{show['seasons'][0]['id']}/episodes").json()["items"]


def _sql(tmp_path, query, *args):
    with closing(sqlite3.connect(tmp_path / "mediad.db")) as conn:
        return conn.execute(query, args).fetchall()


def test_what_is_asked_again_is_what_was_fetched_before_the_limit(tmp_path):
    client = authed(_app(tmp_path, FakeTmdb(), Clock()))
    source = client.post("/sources", json=webdav("http://nas/m")).json()["id"]
    with closing(db.connect(str(tmp_path / "mediad.db"))) as conn:

        def due(days):
            return enrich.count_pending(conn, source, stamp(START + timedelta(days=days) - REFRESH_AFTER))

        assert due(0) == due(149) == 0  # recent: nothing to ask
        assert due(151) == 3  # getting old: Alien, Show and its season, each by its TMDB id
    assert {row[0] for row in _sql(tmp_path, "SELECT fetched_at FROM movie UNION SELECT fetched_at FROM image")} == {
        stamp(START)
    }


def test_data_getting_old_is_refreshed_by_its_tmdb_id_without_a_scan(tmp_path, monkeypatch):
    fake, clock = FakeTmdb(), Clock()
    source, media_id = _first_run(tmp_path, fake, clock)
    monkeypatch.setitem(tmdb_mock.MOVIE_DETAILS[348], "overview", "Refreshed.")
    episodes = tmdb_mock.SEASONS[77, 1]["episodes"]
    monkeypatch.setitem(tmdb_mock.SEASONS[77, 1], "episodes", episodes[1:])  # TMDB no longer has episode 1
    fake.calls.clear()
    fake.images.clear()
    clock.now = START + REFRESH_AFTER + timedelta(days=1)
    with _restarted(tmp_path, fake, clock) as client:
        _until(lambda: _enrichment(client, source) == "done")
        assert sorted(fake.calls) == ["/movie/348", "/tv/77", "/tv/77/season/1"]  # by id: no search
        alien = _alien(client)
        assert (alien["overview"], alien["match"], alien["attribution"]) == ("Refreshed.", "auto", tmdb.ATTRIBUTION)
        assert client.get(alien["poster_large"]).content == image_bytes("/t/p/w780/alien.jpg")
        _, episodes = _show(client)
        assert (episodes[0]["title"], episodes[0]["overview"]) == ("First Look", None)  # its file name again
    assert {"/t/p/w185/alien.jpg", "/t/p/w780/alien.jpg"} <= set(fake.images)  # the files are fetched again
    assert _sql(tmp_path, "SELECT fetched_at FROM movie") == [(stamp(clock.now),)]
    assert _sql(tmp_path, "SELECT position_ms FROM progress WHERE media_id = ?", media_id) == [(60000,)]


def test_a_correction_keeps_its_title_and_its_tmdb_id_when_it_is_refreshed(tmp_path, monkeypatch):
    fake, clock = FakeTmdb(), Clock()
    source, _ = _first_run(tmp_path, fake, clock)
    with closing(sqlite3.connect(tmp_path / "mediad.db")) as conn, conn:  # what a correction (#104) leaves
        conn.execute("UPDATE movie SET title = 'My Alien', sort_title = 'my alien', locked = 1, match = 'manual'")
    monkeypatch.setitem(tmdb_mock.MOVIE_DETAILS[348], "overview", "Refreshed.")
    clock.now = START + REFRESH_AFTER + timedelta(days=1)
    with _restarted(tmp_path, fake, clock) as client:
        _until(lambda: _enrichment(client, source) == "done")
        alien = _alien(client)
        assert (alien["title"], alien["match"], alien["overview"]) == ("My Alien", "manual", "Refreshed.")
    assert _sql(tmp_path, "SELECT tmdb_id, locked FROM movie") == [(348, 1)]


def test_a_correction_keeps_its_title_and_its_tmdb_id_when_its_data_is_deleted(tmp_path):
    fake, clock = FakeTmdb(), Clock()
    source, _ = _first_run(tmp_path, fake, clock)
    with closing(sqlite3.connect(tmp_path / "mediad.db")) as conn, conn:
        conn.execute("UPDATE movie SET title = 'My Alien', sort_title = 'my alien', locked = 1, match = 'manual'")
    fake.down = True
    clock.now = START + KEEP_AT_MOST + timedelta(days=1)
    with _restarted(tmp_path, fake, clock) as client:
        _until(lambda: _enrichment(client, source) == "unavailable")
        alien = _alien(client)
        assert (alien["title"], alien["match"], alien["overview"]) == ("My Alien", "manual", None)
    assert _sql(tmp_path, "SELECT tmdb_id, locked FROM movie") == [(348, 1)]

    fake.down = False
    fake.calls.clear()
    clock.now += timedelta(days=1)
    with _restarted(tmp_path, fake, clock) as client:
        _until(lambda: _enrichment(client, source) == "done")
        assert "/movie/348" in fake.calls and "/search/movie" not in fake.calls  # by its id, not by its title
        alien = _alien(client)
        assert (alien["title"], alien["match"]) == ("My Alien", "manual")
        assert alien["overview"].startswith("In space")


def test_old_images_are_asked_every_day_without_a_film_due_until_the_host_answers(tmp_path):
    fake, clock = FakeTmdb(), Clock()
    source, _ = _first_run(tmp_path, fake, clock)
    fake.images_down = True

    clock.now = START + REFRESH_AFTER + timedelta(days=1)
    with _restarted(tmp_path, fake, clock) as client:
        _until(lambda: _enrichment(client, source) == "unavailable")  # the films are refreshed, not the images
    assert _sql(tmp_path, "SELECT fetched_at FROM movie") == [(stamp(clock.now),)]
    assert _sql(tmp_path, "SELECT DISTINCT fetched_at FROM image") == [(stamp(START),)]

    fake.images.clear()
    clock.now += timedelta(days=1)
    with _restarted(tmp_path, fake, clock) as client:
        _until(lambda: _enrichment(client, source) == "unavailable")  # nothing but the images is due
    assert fake.images

    clock.now = START + KEEP_AT_MOST + timedelta(days=1)
    with _restarted(tmp_path, fake, clock) as client:
        _until(lambda: _enrichment(client, source) == "unavailable")  # their files are deleted, then asked
        alien = _alien(client)
        assert alien["overview"].startswith("In space")  # refreshed on day 151: kept
        assert client.get(alien["poster_large"]).status_code == 404
    assert list((tmp_path / "cache" / "images").iterdir()) == []

    fake.images_down = False
    clock.now += timedelta(days=1)
    with _restarted(tmp_path, fake, clock) as client:
        _until(lambda: _enrichment(client, source) == "done")
        assert client.get(_alien(client)["poster_large"]).content == image_bytes("/t/p/w780/alien.jpg")


def test_data_tmdb_cannot_refresh_is_kept_until_6_months_then_deleted_and_fetched_again(tmp_path):
    fake, clock = FakeTmdb(), Clock()
    source, media_id = _first_run(tmp_path, fake, clock)
    folder = tmp_path / "cache" / "images"
    fake.down = fake.images_down = True

    clock.now = START + REFRESH_AFTER + timedelta(days=1)
    with _restarted(tmp_path, fake, clock) as client:
        _until(lambda: _enrichment(client, source) == "unavailable")
        assert _alien(client)["overview"].startswith("In space")  # not 6 months old: kept

    clock.now = START + KEEP_AT_MOST + timedelta(days=1)
    with _restarted(tmp_path, fake, clock) as client:
        _until(lambda: _enrichment(client, source) == "unavailable")  # deleted first, then asked again
        alien = _alien(client)
        assert {k: alien[k] for k in ("overview", "rating", "age_rating", "genres", "cast", "match")} == {
            "overview": None, "rating": None, "age_rating": None, "genres": [], "cast": [], "match": None,
        }  # fmt: skip
        assert (alien["attribution"], alien["poster"], alien["poster_large"], alien["backdrop"]) == (None,) * 4
        show, episodes = _show(client)
        assert (show["overview"], show["attribution"], show["seasons"][0]["title"]) == (None, None, None)
        assert (episodes[0]["title"], episodes[0]["overview"], episodes[0]["air_date"]) == ("First Look", None, None)
    assert list(folder.iterdir()) == []  # the image files too; their rows stay, without files
    assert _sql(tmp_path, "SELECT count(*) FROM genre") == [(0,)]
    assert _sql(tmp_path, "SELECT position_ms FROM progress WHERE media_id = ?", media_id) == [(60000,)]

    fake.down = fake.images_down = False
    fake.calls.clear()
    clock.now += timedelta(days=1)
    with _restarted(tmp_path, fake, clock) as client:
        _until(lambda: _enrichment(client, source) == "done")
        assert "/search/movie" in fake.calls  # searched again by its title
        alien = _alien(client)
        assert alien["overview"].startswith("In space") and alien["attribution"] == tmdb.ATTRIBUTION
        assert client.get(alien["poster_large"]).status_code == 200


def test_without_a_token_the_data_is_deleted_at_6_months_too(tmp_path):
    fake, clock = FakeTmdb(), Clock()
    source, _ = _first_run(tmp_path, fake, clock)
    clock.now = START + KEEP_AT_MOST + timedelta(days=1)
    with _restarted(tmp_path, fake, clock, token=None) as client:
        _until(lambda: _alien(client)["overview"] is None)
        assert _enrichment(client, source) == "no_token"


@pytest.mark.parametrize("token", ["token", None])
def test_what_an_extension_gave_is_neither_refreshed_nor_deleted(tmp_path, token):
    conn = db.open_database(None)
    conn.execute("INSERT INTO source (kind, url, name, content) VALUES ('webdav', 'http://nas/m', 'NAS', 'mixed')")
    files = ("Films/Home Film (2001).mkv", "Series/Home/Season 1/Home.S01E01.mkv")
    apply_scan(conn, "1", [Entry(path=f"/{f}", is_dir=False, size=1, mtime="t", fingerprint=f) for f in files])
    update_catalogue(conn, "1")

    async def ask_extensions(kind, title, year):
        return tmdb.Details(tmdb_id=None, overview="Given.", genres=["Home"], extension_id="org.dvl.test",
                            attribution="Data from Films.")  # fmt: skip

    with httpx.Client(transport=FakeTmdb().transport) as http:
        api = tmdb.Tmdb(http, token) if token else None
        progress = SimpleNamespace(matched=0, not_found=0, left=0)
        asyncio.run(enrich.enrich_source(conn, "1", api, ask_extensions, progress, stamp(START), ""))
    assert progress.matched == 2
    much_later = stamp(START + 3 * KEEP_AT_MOST)
    assert enrich.count_pending(conn, "1", much_later) == 0
    assert enrich.expire(conn, much_later) == 0
    kept = "SELECT overview, attribution, match, fetched_at FROM {}"
    for table in ("movie", "series"):
        assert conn.execute(kept.format(table)).fetchall() == [("Given.", "Data from Films.", "auto", None)]
    assert conn.execute("SELECT name FROM genre").fetchall() == [("Home",)]


def test_the_videos_of_an_extension_are_never_asked_to_tmdb(tmp_path):
    fake, clock = FakeTmdb(), Clock()
    source, _ = _first_run(tmp_path, fake, clock)
    with closing(sqlite3.connect(tmp_path / "mediad.db")) as conn, conn:
        # Before the source of the user in the list, so that the check of that one ends last.
        conn.execute("INSERT INTO source (id, kind, url, name, content) VALUES (0, 'extension', '', 'Films', 'movies')")
        conn.execute("INSERT INTO media (id, source_id, path, size, added_at) VALUES (900, 0, 'heat', 1, 't')")
        conn.execute("INSERT INTO movie (media_id, title, sort_title, year) VALUES (900, 'Heat', 'heat', 1995)")
    fake.calls.clear()
    clock.now = START + REFRESH_AFTER + timedelta(days=1)
    with _restarted(tmp_path, fake, clock) as client:
        _until(lambda: _enrichment(client, source) == "done")
    assert sorted(fake.calls) == ["/movie/348", "/tv/77", "/tv/77/season/1"]  # no search: TMDB knows « Heat »
    assert _sql(tmp_path, "SELECT match FROM movie WHERE media_id = 900") == [(None,)]


def test_without_a_token_an_extension_is_asked_but_nothing_is_refreshed(tmp_path):
    fake, clock = FakeTmdb(), Clock()
    source, _ = _first_run(tmp_path, fake, clock)
    with closing(sqlite3.connect(tmp_path / "mediad.db")) as conn, conn:
        conn.execute(
            "INSERT INTO extension (id, name, version, type, api_version, author, path, state, installed_at) "
            "VALUES ('org.dvl.test', 'Films', '1.0.0', 'metadata', 1, 'DVL', '', 'stopped', 't')"
        )
        conn.execute("INSERT INTO extension_permission VALUES ('org.dvl.test', 'library.write', 't')")
    fake.calls.clear()
    clock.now = START + REFRESH_AFTER + timedelta(days=1)
    client = authed(_app(tmp_path, fake, clock, token=None))
    client.post(f"/sources/{source}/index")
    enrichment = client.get(f"/sources/{source}/index").json()["enrichment"]
    assert (enrichment["state"], enrichment["left"]) == ("no_token", 0)
    assert fake.calls == []
    assert _alien(client)["overview"].startswith("In space")


def test_a_genre_an_album_uses_stays_when_the_movies_lose_theirs():
    conn = db.open_database(None)
    conn.execute("INSERT INTO source (kind, url, name, content) VALUES ('webdav', 'http://nas/m', 'NAS', 'mixed')")
    conn.execute("INSERT INTO media (id, source_id, path, size, added_at) VALUES (1, 1, '/a.mkv', 1, 't')")
    conn.execute(
        "INSERT INTO movie (id, media_id, title, sort_title, match, fetched_at) VALUES (1, 1, 'A', 'a', 'auto', ?)",
        (stamp(START),),
    )
    conn.execute("INSERT INTO genre (id, name) VALUES (1, 'Drama'), (2, 'Horror')")
    conn.execute("INSERT INTO movie_genre (movie_id, genre_id) VALUES (1, 1), (1, 2)")
    conn.execute("INSERT INTO album (id, title, sort_title) VALUES (1, 'Songs', 'songs')")
    conn.execute("INSERT INTO album_genre (album_id, genre_id) VALUES (1, 1)")
    assert enrich.expire(conn, stamp(START + timedelta(seconds=1))) == 1
    assert conn.execute("SELECT name FROM genre").fetchall() == [("Drama",)]


def test_a_source_is_due_for_the_old_images_of_its_own_films_only():
    conn = db.open_database(None)
    conn.execute("INSERT INTO source (kind, url, name, content) VALUES ('webdav', 'http://nas/m', 'NAS', 'mixed'), "
                 "('webdav', 'http://nas/n', 'Other', 'mixed')")  # fmt: skip
    conn.execute("INSERT INTO media (id, source_id, path, size, added_at) VALUES (1, 1, '/a.mkv', 1, 't')")
    conn.execute(
        "INSERT INTO image (id, url, last_used_at, fetched_at) VALUES (1, ?, 't', ?), (2, ?, 't', NULL)",
        (tmdb.image_url("/a.jpg"), stamp(START), tmdb.image_url("/nothing-uses-it.jpg")),
    )
    conn.execute(
        "INSERT INTO movie (media_id, title, sort_title, match, poster_image_id) VALUES (1, 'A', 'a', 'auto', 1)"
    )
    assert enrich.count_stale_images(conn, "1", stamp(START)) == 0  # downloaded since then
    assert enrich.count_stale_images(conn, "1", stamp(START + timedelta(seconds=1))) == 1
    assert enrich.count_stale_images(conn, "2", stamp(START + timedelta(seconds=1))) == 0
    conn.execute("UPDATE image SET fetched_at = NULL WHERE id = 1")  # its files deleted by `images.expire`
    assert enrich.count_stale_images(conn, "1", stamp(START)) == 1


def _image_cache(tmp_path):
    conn = db.open_database(tmp_path / "mediad.db")
    conn.execute("INSERT INTO image (url, last_used_at) VALUES (?, '2027-01-01')", (tmdb.image_url("/a.jpg"),))
    folder = images.folder_of(tmp_path / "mediad.db")
    folder.mkdir(parents=True)
    return conn, folder


def _download(conn, folder, transport, now):
    with httpx.Client(transport=transport) as http:
        return asyncio.run(images.download(conn, http, folder, 10**9, now))


def test_an_old_image_is_downloaded_again_and_a_size_the_host_dropped_loses_its_file(tmp_path):
    conn, folder = _image_cache(tmp_path)
    fake = FakeTmdb()
    assert _download(conn, folder, fake.transport, START)
    fake.images.clear()
    assert _download(conn, folder, fake.transport, START + timedelta(days=149)) and fake.images == []  # recent
    later = START + REFRESH_AFTER + timedelta(days=1)
    assert _download(conn, folder, fake.transport, later)
    assert fake.images == ["/t/p/w185/a.jpg", "/t/p/w780/a.jpg"]
    assert conn.execute("SELECT fetched_at FROM image").fetchone() == (stamp(later),)

    def no_thumbnail(request):
        if "/w185/" in request.url.path:
            return httpx.Response(404)
        return httpx.Response(200, content=b"large", headers={"content-type": "image/jpeg"})

    assert _download(conn, folder, httpx.MockTransport(no_thumbnail), later + REFRESH_AFTER + timedelta(days=1))
    thumb, large = conn.execute("SELECT thumb_file, large_file FROM image").fetchone()
    assert thumb is None and [p.name for p in folder.iterdir()] == [large]  # no file left that no row knows


def test_only_the_tmdb_images_expire_and_their_rows_stay(tmp_path):
    conn, folder = _image_cache(tmp_path)
    assert _download(conn, folder, FakeTmdb().transport, START)
    cover = images.save_embedded(folder, b"cover", ".jpg")
    images.link_saved(conn, cover)
    conn.execute("UPDATE image SET fetched_at = ?", (stamp(START),))  # the cover too: only its URL tells
    assert images.expire(conn, folder, stamp(START + timedelta(seconds=1))) == 1
    assert [p.name for p in folder.iterdir()] == [cover.file]
    assert conn.execute("SELECT thumb_file, large_file, bytes, fetched_at FROM image WHERE id = 1").fetchone() == (
        None,
        None,
        0,
        None,
    )


def test_migration_0014_dates_what_was_fetched_before_it_with_the_start_of_the_project(tmp_path):
    folder = tmp_path / "migrations"
    folder.mkdir()
    for path in db.migrations()[:13]:
        shutil.copy(path, folder)
    conn = db.connect(":memory:")
    db.migrate(conn, folder)
    conn.execute("INSERT INTO source (id, kind, url, name, content) VALUES (1, 'webdav', 'http://n/m', 'NAS', 'mixed')")
    for media_id in (1, 2, 3):
        conn.execute("INSERT INTO media (id, source_id, path, size, added_at) VALUES (?, 1, ?, 1, 't')",
                     (media_id, f"/{media_id}.mkv"))  # fmt: skip
    conn.execute(
        "INSERT INTO movie (media_id, title, sort_title, match, tmdb_id) VALUES "
        "(1, 'Found', 'found', 'auto', 1), (2, 'Not asked', 'not asked', NULL, NULL), "
        "(3, 'Renamed since', 'renamed since', NULL, 2)"
    )
    base = "https://image.tmdb.org/t/p/original"
    conn.execute(
        "INSERT INTO image (url, thumb_file, large_file, bytes, last_used_at) VALUES "
        f"('{base}/a.jpg', 'a', 'b', 2, 't'), ('{base}/b.jpg', NULL, NULL, 0, 't'), "
        "('embedded:c.jpg', 'c', 'c', 1, 't')"
    )
    db.migrate(conn)
    assert conn.execute("SELECT fetched_at FROM movie ORDER BY id").fetchall() == [
        (PROJECT_START,),
        (None,),
        (PROJECT_START,),
    ]
    assert conn.execute("SELECT fetched_at FROM image ORDER BY id").fetchall() == [(PROJECT_START,), (None,), (None,)]
