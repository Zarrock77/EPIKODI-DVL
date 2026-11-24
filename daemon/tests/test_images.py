"""Image cache (#279): downloaded once after the enrichment, kept next to the database, served by the daemon."""

import hashlib
import shutil
import sqlite3

from authed import LOCAL, authed, webdav
from dav_mock import flat_share
from tmdb_mock import FakeTmdb, image_bytes

from mediad import db
from mediad.api.app import create_app, create_app_from_settings
from mediad.config import Settings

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
