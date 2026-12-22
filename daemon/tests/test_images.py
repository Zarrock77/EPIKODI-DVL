"""Image cache (#279, #280): downloaded once after the enrichment, kept next to the database, capped, served."""

import asyncio
import hashlib
import inspect
import shutil
import sqlite3
import time
from concurrent.futures import ThreadPoolExecutor
from contextlib import closing

import httpx
import pytest
from authed import LOCAL, LOCAL_HEADERS, authed, webdav
from dav_mock import flat_share
from test_profiles import phone
from tmdb_mock import FakeTmdb, image_bytes

from mediad import db
from mediad.api.app import create_app, create_app_from_settings
from mediad.config import Settings
from mediad.library import images, tmdb

FILES = ("Films/Alien (1979).mkv", "Films/Alien.1979.Directors.Cut.mkv", "Series/Show/Season 1/Show.S01E01.mkv")


def _app(tmp_path, fake):
    client = authed(create_app(LOCAL, tmdb_token="t", webdav_transport=flat_share(*FILES),
                               tmdb_transport=fake.transport, db_path=tmp_path / "mediad.db"))  # fmt: skip
    # Adding a source indexes it: the index, the enrichment and the downloads have run when it returns.
    source = client.post("/sources", json=webdav("http://nas/m")).json()["id"]
    return client, source


def _alien(client):
    movie = client.get("/movies").json()["items"][0]
    return movie, client.get(f"/movies/{movie['id']}").json()


def test_two_sizes_are_stored_and_the_bytes_served_are_the_bytes_downloaded(tmp_path):
    fake = FakeTmdb()
    client, _ = _app(tmp_path, fake)
    movie, detail = _alien(client)
    assert movie["poster"].endswith("?size=thumb") and detail["poster_large"].endswith("?size=large")

    thumb = client.get(movie["poster"])
    assert thumb.content == image_bytes("/t/p/w185/alien.jpg")
    assert thumb.headers["content-type"] == "image/jpeg"
    assert thumb.headers["cache-control"] == "private, max-age=31536000, immutable"
    assert client.get(detail["poster_large"]).content == image_bytes("/t/p/w780/alien.jpg")
    assert client.get(detail["backdrop"]).content == image_bytes("/t/p/w780/alien-wide.jpg")

    url = "https://image.tmdb.org/t/p/w185/alien.jpg"  # the name is the SHA-256 of the URL plus its extension
    assert (tmp_path / "cache" / "images" / (hashlib.sha256(url.encode()).hexdigest() + ".jpg")).is_file()
    show = client.get(f"/series/{client.get('/series').json()['items'][0]['id']}").json()
    assert client.get(show["seasons"][0]["poster"]).content == image_bytes("/t/p/w185/s1.jpg")
    assert show["backdrop"] is None  # TMDB gave none


def test_continue_watching_shows_the_poster_of_the_movie_and_of_the_series_of_the_episode(tmp_path):
    client, _ = _app(tmp_path, FakeTmdb())
    movie, _ = _alien(client)
    show = client.get("/series").json()["items"][0]
    season = client.get(f"/series/{show['id']}").json()["seasons"][0]["id"]
    episode = client.get(f"/seasons/{season}/episodes").json()["items"][0]
    client.post("/profiles/1/activate")
    with closing(sqlite3.connect(tmp_path / "mediad.db", isolation_level=None)) as conn:
        for media_id, at in ((movie["media_id"], "2026-12-14T10"), (episode["media_id"], "2026-12-14T11")):
            conn.execute(
                "INSERT INTO progress (profile_id, media_id, position_ms, duration_ms, watched, updated_at) "
                "VALUES (1, ?, 60000, 600000, 0, ?)",
                (media_id, at),
            )
    page = client.get("/continue-watching").json()
    assert [(item["kind"], item["poster"]) for item in page["items"]] == [
        ("episode", show["poster"]),
        ("movie", movie["poster"]),
    ]
    assert client.get(page["items"][0]["poster"]).content == image_bytes("/t/p/w185/show.jpg")
    assert page["attribution"] == tmdb.ATTRIBUTION


def test_the_same_url_is_stored_once_and_never_downloaded_again(tmp_path):
    fake = FakeTmdb()
    client, source = _app(tmp_path, fake)
    first, second = client.get("/movies").json()["items"]  # the two Alien files: one poster
    assert first["poster"] == second["poster"]
    assert fake.images.count("/t/p/w185/alien.jpg") == 1
    files = sorted(p.name for p in (tmp_path / "cache" / "images").iterdir())
    assert len(files) == len(set(fake.images)) == 2 * 4  # alien, alien-wide, show, s1: two sizes each

    fake.images.clear()
    with sqlite3.connect(tmp_path / "mediad.db") as other:  # rows that lost their files, files still there
        other.execute("UPDATE image SET thumb_file = NULL, large_file = NULL")
    client.post(f"/sources/{source}/index")
    assert fake.images == []
    assert client.get(first["poster"]).status_code == 200


def test_an_image_never_fetched_is_a_404_and_a_failed_download_is_tried_again(tmp_path):
    fake = FakeTmdb()
    fake.images_down = True
    client, source = _app(tmp_path, fake)
    assert client.get("/sources/" + source + "/index").json()["enrichment"]["matched"] == 3  # metadata stored
    movie, _ = _alien(client)
    response = client.get(movie["poster"])
    assert response.status_code == 404 and response.json()["code"] == "not_found"
    assert len(fake.images) == 1  # the host is down: the other downloads did not wait for it
    assert client.get("/images/999?size=thumb").status_code == 404

    fake.images_down = False
    client.post(f"/sources/{source}/index")  # nothing left to ask TMDB, the images are fetched
    assert client.get(movie["poster"]).content == image_bytes("/t/p/w185/alien.jpg")


def test_nothing_outside_cache_images_can_be_read(tmp_path):
    client, _ = _app(tmp_path, FakeTmdb())
    with sqlite3.connect(tmp_path / "mediad.db") as other:  # a row that would point elsewhere
        other.execute("UPDATE image SET thumb_file = '../../mediad.db' WHERE id = 1")
        other.execute("UPDATE image SET large_file = ? WHERE id = 1", (str(tmp_path / "mediad.db"),))
    assert client.get("/images/1?size=thumb").status_code == 404
    assert client.get("/images/1?size=large").status_code == 404
    for bad in ("/images/..%2F..%2Fmediad.db?size=thumb", "/images/1?size=../../mediad.db", "/images/1"):
        assert client.get(bad).status_code in (404, 422), bad  # the id is an integer, the size a word


def test_the_image_route_runs_on_the_event_loop(tmp_path):
    # It writes last_used_at: from the threadpool it could join, and lose with, a transaction of the enrichment.
    client, _ = _app(tmp_path, FakeTmdb())
    route = next(r for r in client.app.routes if getattr(r, "path", "") == "/images/{image_id}")
    assert inspect.iscoroutinefunction(route.endpoint)


def _fetch_from(tmp_path, answer):
    """`images._fetch` of one URL against a host that gives `answer`; also returns what the folder holds."""
    with httpx.Client(transport=httpx.MockTransport(lambda request: answer)) as http:
        result = images._fetch(http, tmdb.image_url("/a.jpg"), tmp_path)
    return result, sorted(p.name for p in tmp_path.iterdir())


def test_a_body_that_is_not_an_image_is_not_kept(tmp_path):
    page = httpx.Response(200, html="<html>Service unavailable</html>")  # an error page sent with a 200
    assert _fetch_from(tmp_path, page) == (None, [])


def test_a_body_above_the_limit_is_not_kept(tmp_path, monkeypatch):
    monkeypatch.setattr(images, "MAX_IMAGE_BYTES", 10)
    big = httpx.Response(200, content=iter([b"x" * 8, b"x" * 8]), headers={"content-type": "image/jpeg"})
    assert _fetch_from(tmp_path, big) == (None, [])  # stopped while streaming, the .part removed
    small = httpx.Response(200, content=b"x" * 10, headers={"content-type": "image/jpeg"})
    (name, size), files = _fetch_from(tmp_path, small)
    assert size == 10 and files == [name]


def test_a_download_cut_halfway_leaves_no_part_file(tmp_path):
    def body():
        yield b"half an image"
        raise httpx.ReadError("the connection was cut")

    cut = httpx.Response(200, content=body(), headers={"content-type": "image/jpeg"})
    with pytest.raises(images.ImageHostDown):  # like an unreachable host: the other downloads stop too
        _fetch_from(tmp_path, cut)
    assert list(tmp_path.iterdir()) == []


def test_two_sources_enriched_at_the_same_time_cache_every_image(tmp_path):
    fake = FakeTmdb()

    def slow_images(request):  # the two runs ask the same images while the first answers are on their way
        if request.url.host == "image.tmdb.org":
            time.sleep(0.2)
        return fake.transport.handle_request(request)

    app = create_app(LOCAL, tmdb_token="t", webdav_transport=flat_share(*FILES),
                     tmdb_transport=httpx.MockTransport(slow_images), db_path=tmp_path / "mediad.db")  # fmt: skip
    with authed(app) as client:  # entered: one event loop, so the two enrichments really run together
        with ThreadPoolExecutor(2) as pool:
            added = pool.map(lambda host: client.post("/sources", json=webdav(f"http://{host}/m")), ("nas", "nas2"))
            sources = [response.json()["id"] for response in added]
        states = [client.get(f"/sources/{source}/index").json()["enrichment"]["state"] for source in sources]
    assert states == ["done", "done"]
    with sqlite3.connect(tmp_path / "mediad.db") as other:
        assert other.execute(
            "SELECT count(*) FROM image WHERE thumb_file IS NULL OR large_file IS NULL"
        ).fetchone() == (0,)
    assert not list((tmp_path / "cache" / "images").glob("*.part"))


@pytest.mark.parametrize(("broken", "end"), [(False, "done"), (True, "failed")])
def test_the_enrichment_runs_until_its_images_are_there(tmp_path, monkeypatch, broken, end):
    """A client reads the library again when the state leaves `running`: the posters must answer then."""
    seen = []
    client, source = _app(tmp_path, FakeTmdb())
    download = images.download

    async def watched(*args):
        seen.append(client.get(f"/sources/{source}/index").json()["enrichment"]["state"])
        if broken:
            raise RuntimeError("unexpected")
        return await download(*args)

    monkeypatch.setattr(images, "download", watched)
    client.post(f"/sources/{source}/index")
    assert seen == ["running"]
    assert client.get(f"/sources/{source}/index").json()["enrichment"]["state"] == end  # never stuck on `running`


def test_a_request_updates_last_used_at(tmp_path):
    client, _ = _app(tmp_path, FakeTmdb())
    with sqlite3.connect(tmp_path / "mediad.db") as other:
        other.execute("UPDATE image SET last_used_at = '2000-01-01T00:00:00.000Z'")
    client.get("/images/1?size=thumb")
    with sqlite3.connect(tmp_path / "mediad.db") as other:
        used = dict(other.execute("SELECT id, last_used_at FROM image"))
    assert used[1] > "2026" and used[2] == "2000-01-01T00:00:00.000Z"


def test_the_folder_is_created_next_to_the_database(tmp_path):
    path = tmp_path / "data" / "mediad.db"
    # The packaged executable starts the same way (mediad/__main__.py).
    create_app_from_settings(Settings(local_token="x", mdns=False, db_path=path))
    assert (tmp_path / "data" / "cache" / "images").is_dir()


def test_migration_0009_turns_the_tmdb_paths_into_image_rows(tmp_path):
    folder = tmp_path / "migrations"
    folder.mkdir()
    for path in db.migrations()[:8]:
        shutil.copy(path, folder)
    conn = db.connect(":memory:")
    db.migrate(conn, folder)
    conn.execute(
        "INSERT INTO source (id, kind, url, name, content) VALUES (1, 'webdav', 'http://nas/m', 'NAS', 'mixed')"
    )
    conn.execute("INSERT INTO media (id, source_id, path, size, added_at) VALUES (1, 1, '/a.mkv', 1, 't')")
    conn.execute("INSERT INTO media (id, source_id, path, size, added_at) VALUES (2, 1, '/b.mkv', 1, 't')")
    conn.execute(
        "INSERT INTO movie (media_id, title, sort_title, poster_path, backdrop_path) VALUES "
        "(1, 'A', 'a', '/p.jpg', NULL), (2, 'B', 'b', '/p.jpg', '/w.jpg')"
    )
    db.migrate(conn)
    rows = conn.execute(
        "SELECT i.url, b.url FROM movie m JOIN image i ON i.id = m.poster_image_id "
        "LEFT JOIN image b ON b.id = m.backdrop_image_id ORDER BY m.id"
    ).fetchall()
    base = "https://image.tmdb.org/t/p/original"
    assert rows == [(base + "/p.jpg", None), (base + "/p.jpg", base + "/w.jpg")]
    assert conn.execute("SELECT count(*) FROM image WHERE thumb_file IS NULL").fetchone()[0] == 2
    assert "poster_path" not in {row[1] for row in conn.execute("PRAGMA table_info(movie)")}


# The cap and the eviction (#280)


def _cache(tmp_path, *names):
    """A database with one image row per TMDB file name, used in this order (the first is the oldest)."""
    conn = db.open_database(tmp_path / "mediad.db")
    for day, name in enumerate(names, start=1):
        used = f"2026-01-{day:02d}T00:00:00.000Z"
        conn.execute("INSERT INTO image (url, last_used_at) VALUES (?, ?)", (tmdb.image_url(name), used))
    folder = images.folder_of(tmp_path / "mediad.db")
    folder.mkdir(parents=True)
    return conn, folder


def _download(conn, fake, folder, cap):
    with httpx.Client(transport=fake.transport) as http:
        return asyncio.run(images.download(conn, http, folder, cap))


def _kept(conn):
    return [row[0] for row in conn.execute("SELECT url FROM image WHERE bytes > 0 ORDER BY id")]


def test_above_the_cap_the_oldest_files_go_first_and_their_rows_stay(tmp_path):
    fake = FakeTmdb()
    conn, folder = _cache(tmp_path, "/a.jpg", "/b.jpg", "/c.jpg")
    assert _download(conn, fake, folder, cap=10**6)
    size = conn.execute("SELECT bytes FROM image WHERE id = 1").fetchone()[0]  # the three are the same size

    assert images.evict(conn, folder, cap=2 * size) == 1
    assert _kept(conn) == [tmdb.image_url("/b.jpg"), tmdb.image_url("/c.jpg")]
    assert conn.execute("SELECT thumb_file, large_file, bytes FROM image WHERE id = 1").fetchone() == (None, None, 0)
    assert len(list(folder.iterdir())) == 4  # two sizes of b and c
    assert images.evict(conn, folder, cap=2 * size) == 0  # under the cap: nothing more

    # The evicted image is asked again, so it comes back at the next download and the oldest one goes.
    assert images.file_for(conn, folder, 1, "thumb") is None
    fake.images.clear()
    assert _download(conn, fake, folder, cap=2 * size)
    assert fake.images == ["/t/p/w185/a.jpg", "/t/p/w780/a.jpg"]
    images.evict(conn, folder, cap=2 * size)
    assert _kept(conn) == [tmdb.image_url("/a.jpg"), tmdb.image_url("/c.jpg")]

    fake.images.clear()  # b was not asked again: it is not fetched only to be evicted again
    assert _download(conn, fake, folder, cap=2 * size) and fake.images == []


def test_a_size_whose_file_was_deleted_is_fetched_again_when_the_other_could_not_be(tmp_path, monkeypatch):
    fake = FakeTmdb()
    conn, folder = _cache(tmp_path, "/a.jpg")
    assert _download(conn, fake, folder, cap=10**6)
    thumb, large = conn.execute("SELECT thumb_file, large_file FROM image").fetchone()
    unlink = type(folder).unlink

    def busy(path, missing_ok=False):  # the large file is being sent on Windows: it cannot go yet
        if path.name == large:
            raise PermissionError("in use")
        unlink(path, missing_ok=missing_ok)

    monkeypatch.setattr(type(folder), "unlink", busy)
    assert images.evict(conn, folder, cap=0) == 0
    # Only the large file still counts: the eviction must not go on deleting for the thumbnail that is gone.
    left = (folder / large).stat().st_size
    assert conn.execute("SELECT thumb_file, large_file, bytes FROM image").fetchone() == (None, large, left)
    monkeypatch.undo()

    fake.images.clear()  # the thumbnail is gone: the next download fetches it, the large file is still there
    assert _download(conn, fake, folder, cap=10**6) and fake.images == ["/t/p/w185/a.jpg"]
    assert conn.execute("SELECT thumb_file FROM image").fetchone() == (thumb,)


def test_an_evicted_image_answers_404_and_comes_back_at_the_next_enrichment(tmp_path):
    fake = FakeTmdb()
    client = authed(create_app(LOCAL, tmdb_token="t", webdav_transport=flat_share(*FILES),
                               tmdb_transport=fake.transport, db_path=tmp_path / "mediad.db",
                               image_cache_bytes=1))  # fmt: skip
    # Adding the source indexes it: one image is downloaded, then evicted, as it is above the cap.
    source = client.post("/sources", json=webdav("http://nas/m")).json()["id"]
    poster = client.get("/movies").json()["items"][0]["poster"]
    assert client.get(poster).status_code == 404  # asked: it comes back at the next enrichment
    assert client.get("/sources/" + source + "/index").json()["enrichment"]["state"] == "done"

    fake.images.clear()
    with sqlite3.connect(tmp_path / "mediad.db") as other:
        assert other.execute("SELECT count(*) FROM image WHERE bytes = 0").fetchone()[0] == 4  # every row stays
    client.post(f"/sources/{source}/index")
    assert fake.images == ["/t/p/w185/alien.jpg", "/t/p/w780/alien.jpg"]


def test_the_eviction_runs_at_startup(tmp_path):
    _app(tmp_path, FakeTmdb())
    with sqlite3.connect(tmp_path / "mediad.db") as other:
        other.execute("UPDATE image SET last_used_at = '2000-01-01T00:00:00.000Z' WHERE id = 1")
        total = other.execute("SELECT sum(bytes) FROM image").fetchone()[0]
    create_app(LOCAL, db_path=tmp_path / "mediad.db", image_cache_bytes=total - 1)
    with sqlite3.connect(tmp_path / "mediad.db") as other:
        assert other.execute("SELECT id FROM image WHERE bytes = 0").fetchall() == [(1,)]


def _plays(client, media_id):
    """A player starts `media_id`: its artwork in GET /player, checked against the event and the snapshot."""
    started = {"type": "started", "media_id": media_id, "title": "Now", "kind": "movie", "duration_ms": 90000}
    with client.websocket_connect("/ws/events", headers=LOCAL_HEADERS) as events:
        events.receive_json()
        with client.websocket_connect("/ws/player", headers=LOCAL_HEADERS) as player:
            player.send_json(started)
            _, event, _ = [events.receive_json() for _ in range(3)]  # player.connected, playback.started, queue
            state = client.get("/player").json()["state"]
            with client.websocket_connect("/ws/events", headers=LOCAL_HEADERS) as late:
                assert late.receive_json()["playback"] == state
    assert event["type"] == "playback.started" and event["artwork"] == state["artwork"]
    return state["artwork"]


def test_what_plays_has_the_poster_of_the_film_or_of_the_series_which_a_phone_can_open(tmp_path):
    client, _ = _app(tmp_path, FakeTmdb())
    movie = client.get("/movies").json()["items"][0]
    series = client.get("/series").json()["items"][0]
    season = client.get(f"/series/{series['id']}").json()["seasons"][0]
    episode = client.get(f"/seasons/{season['id']}/episodes").json()["items"][0]

    assert series["poster"] != season["poster"]
    with client:  # one event loop for every WebSocket session, see the fixture of test_events.py
        assert _plays(client, str(movie["media_id"])) == movie["poster"]
        assert _plays(client, str(episode["media_id"])) == series["poster"]
        assert phone(client).get(series["poster"]).content == image_bytes("/t/p/w185/show.jpg")


def test_what_plays_has_no_artwork_without_a_poster_a_library_video_or_a_readable_database(tmp_path, caplog):
    client, _ = _app(tmp_path, FakeTmdb())
    media_id = str(client.get("/movies").json()["items"][0]["media_id"])
    with client:
        for outside in (None, "999", "cast:abc", "9" * 40):
            assert _plays(client, outside) is None
        with sqlite3.connect(tmp_path / "mediad.db") as other:
            other.execute("UPDATE movie SET poster_image_id = NULL")
        assert _plays(client, media_id) is None
        with sqlite3.connect(tmp_path / "mediad.db") as other:
            other.execute("ALTER TABLE movie RENAME TO movie_gone")
        assert _plays(client, media_id) is None  # and the state is there all the same
        assert f"artwork of media {media_id} not read" in caplog.text
