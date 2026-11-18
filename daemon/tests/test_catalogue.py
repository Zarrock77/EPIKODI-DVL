from authed import LOCAL, authed
from dav_mock import flat_share

from mediad.api.app import create_app
from mediad.db import open_database
from mediad.library.catalogue import CatalogueChanges, sort_title, update_catalogue
from mediad.library.index import apply_scan
from mediad.library.webdav import Entry


def _file(path, fingerprint=None):
    return Entry(path=path, is_dir=False, size=1, mtime="t1", fingerprint=fingerprint)


def _index(db, *entries):
    apply_scan(db, "s", list(entries))
    return update_catalogue(db, "s")


def _movies(db):
    return db.execute(
        "SELECT m.path, v.title, v.sort_title, v.year FROM movie v JOIN media m ON m.id = v.media_id"
    ).fetchall()


def _episodes(db):
    return db.execute(
        "SELECT m.path, s.title, n.number, e.number, e.title FROM episode e JOIN season n ON n.id = e.season_id "
        "JOIN series s ON s.id = n.series_id JOIN media m ON m.id = e.media_id ORDER BY m.path"
    ).fetchall()


def test_movies_are_stored_with_their_sort_title():
    db = open_database(None)
    changes = _index(db, _file("/Films/The.Matrix.1999.mkv"))
    assert changes == CatalogueChanges(movies=1)
    assert _movies(db) == [("/Films/The.Matrix.1999.mkv", "The Matrix", "matrix", 1999)]


def test_episodes_of_one_series_share_their_series_and_season():
    db = open_database(None)
    _index(
        db,
        _file("/Series/Show/Season 1/Show.S01E01.mkv"),
        _file("/Series/Show/Season 1/02 - Second.mkv"),
        _file("/Series/Show/Season 2/show.S02E01.mkv"),  # same series, other spelling
    )
    assert db.execute("SELECT count(*) FROM series").fetchone() == (1,)
    assert db.execute("SELECT number FROM season ORDER BY number").fetchall() == [(1,), (2,)]
    assert [(e[2], e[3], e[4]) for e in _episodes(db)] == [(1, 2, "Second"), (1, 1, None), (2, 1, None)]


def test_an_unrecognised_file_stays_and_is_flagged_to_review():
    db = open_database(None)
    assert _index(db, _file("/Films/test5.mkv")) == CatalogueChanges(to_review=1)
    assert db.execute("SELECT path, status, to_review FROM media").fetchall() == [("/Films/test5.mkv", "ok", 1)]
    assert _movies(db) == [] and _episodes(db) == []


def test_a_second_scan_changes_nothing():
    db = open_database(None)
    files = [_file("/a.2008.mkv"), _file("/Show/Season 1/01.mkv"), _file("/test.mkv")]
    _index(db, *files)
    before = (_movies(db), _episodes(db), db.execute("SELECT * FROM series").fetchall())
    assert _index(db, *files) == CatalogueChanges()
    assert (_movies(db), _episodes(db), db.execute("SELECT * FROM series").fetchall()) == before


def test_a_renamed_file_keeps_its_rows_and_is_recognised_again():
    db = open_database(None)
    _index(db, _file("/Films/Sintel.mkv", fingerprint="f1"))
    movie_id = db.execute("SELECT id FROM movie").fetchone()
    assert _index(db, _file("/Films/Sintel (2010).mkv", fingerprint="f1")) == CatalogueChanges(movies=1)
    assert db.execute("SELECT id FROM movie").fetchone() == movie_id
    assert _movies(db) == [("/Films/Sintel (2010).mkv", "Sintel", "sintel", 2010)]


def test_a_file_renamed_from_movie_to_episode_moves_and_empty_series_go():
    db = open_database(None)
    _index(db, _file("/Show/Season 1/01.mkv", fingerprint="f1"))
    _index(db, _file("/Films/Show.2010.mkv", fingerprint="f1"))
    assert [m[1] for m in _movies(db)] == ["Show"]
    assert db.execute("SELECT count(*) FROM series").fetchone() == (0,)
    assert db.execute("SELECT count(*) FROM season").fetchone() == (0,)


def test_a_locked_row_is_left_alone():
    db = open_database(None)
    _index(db, _file("/Films/Wrong.Name.2000.mkv", fingerprint="f1"))
    db.execute("UPDATE movie SET title = 'Right Name', locked = 1")
    assert _index(db, _file("/Films/Other.Name.2001.mkv", fingerprint="f1")) == CatalogueChanges()
    assert _movies(db) == [("/Films/Other.Name.2001.mkv", "Right Name", "wrong name", 2000)]


def test_a_missing_file_keeps_its_rows():
    db = open_database(None)
    _index(db, _file("/a.2008.mkv"), _file("/b.2009.mkv"))
    _index(db, _file("/a.2008.mkv"))
    assert len(_movies(db)) == 2


def test_sort_title():
    assert sort_title("The Office") == "office"
    assert sort_title("Les Misérables") == "misérables"
    assert sort_title("L'Odyssée") == "odyssée"
    assert sort_title("Theodore") == "theodore"
    assert sort_title("A") == "a"


def test_index_route_counts_the_files_to_review():
    client = authed(create_app(LOCAL, webdav_transport=flat_share("a.2008.mkv", "test5.mkv")))
    source = client.post("/sources", json={"url": "http://nas/m"}).json()["id"]
    client.post(f"/sources/{source}/index")
    assert client.get(f"/sources/{source}/index").json()["to_review"] == 1
