from authed import LOCAL, authed, webdav
from dav_mock import flat_share

from mediad.api.app import create_app
from mediad.db import open_database
from mediad.library.catalogue import CatalogueChanges, sort_title, update_catalogue
from mediad.library.index import apply_scan
from mediad.library.webdav import Entry


def _file(path, fingerprint=None):
    return Entry(path=path, is_dir=False, size=1, mtime="t1", fingerprint=fingerprint)


def _db():
    """A database holding the source 1: a media row needs its source."""
    db = open_database(None)
    db.execute("INSERT INTO source (kind, url, name, content) VALUES ('webdav', 'http://nas/m', 'NAS', 'mixed')")
    return db


def _index(db, *entries):
    apply_scan(db, "1", list(entries))
    return update_catalogue(db, "1")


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
    db = _db()
    changes = _index(db, _file("/Films/The.Matrix.1999.mkv"))
    assert changes == CatalogueChanges(movies=1)
    assert _movies(db) == [("/Films/The.Matrix.1999.mkv", "The Matrix", "matrix", 1999)]


def test_episodes_of_one_series_share_their_series_and_season():
    db = _db()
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
    db = _db()
    assert _index(db, _file("/Films/test5.mkv")) == CatalogueChanges(to_review=1)
    assert db.execute("SELECT path, status, to_review FROM media").fetchall() == [("/Films/test5.mkv", "ok", 1)]
    assert _movies(db) == [] and _episodes(db) == []


def test_a_second_scan_changes_nothing():
    db = _db()
    files = [_file("/a.2008.mkv"), _file("/Show/Season 1/01.mkv"), _file("/test.mkv")]
    _index(db, *files)
    before = (_movies(db), _episodes(db), db.execute("SELECT * FROM series").fetchall())
    assert _index(db, *files) == CatalogueChanges()
    assert (_movies(db), _episodes(db), db.execute("SELECT * FROM series").fetchall()) == before


def test_a_renamed_file_keeps_its_rows_and_is_recognised_again():
    db = _db()
    _index(db, _file("/Films/Sintel.mkv", fingerprint="f1"))
    movie_id = db.execute("SELECT id FROM movie").fetchone()
    assert _index(db, _file("/Films/Sintel (2010).mkv", fingerprint="f1")) == CatalogueChanges(movies=1)
    assert db.execute("SELECT id FROM movie").fetchone() == movie_id
    assert _movies(db) == [("/Films/Sintel (2010).mkv", "Sintel", "sintel", 2010)]


def test_a_file_renamed_from_movie_to_episode_moves_and_empty_series_go():
    db = _db()
    _index(db, _file("/Show/Season 1/01.mkv", fingerprint="f1"))
    _index(db, _file("/Films/Show.2010.mkv", fingerprint="f1"))
    assert [m[1] for m in _movies(db)] == ["Show"]
    assert db.execute("SELECT count(*) FROM series").fetchone() == (0,)
    assert db.execute("SELECT count(*) FROM season").fetchone() == (0,)


def test_a_locked_row_is_left_alone():
    db = _db()
    _index(db, _file("/Films/Wrong.Name.2000.mkv", fingerprint="f1"))
    db.execute("UPDATE movie SET title = 'Right Name', locked = 1")
    assert _index(db, _file("/Films/Other.Name.2001.mkv", fingerprint="f1")) == CatalogueChanges()
    assert _movies(db) == [("/Films/Other.Name.2001.mkv", "Right Name", "wrong name", 2000)]


def test_a_missing_file_keeps_its_rows():
    db = _db()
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
    source = client.post("/sources", json=webdav("http://nas/m")).json()["id"]
    client.post(f"/sources/{source}/index")
    assert client.get(f"/sources/{source}/index").json()["to_review"] == 1


def test_specials_are_season_0_and_a_double_episode_keeps_its_last_number():
    db = _db()
    _index(db, _file("/Show/Season 1/Show.S01E01E02.mkv"), _file("/Show/Specials/Show.S00E01.mkv"))
    assert db.execute("SELECT number FROM season ORDER BY number").fetchall() == [(0,), (1,)]
    assert db.execute("SELECT number, last_number FROM episode ORDER BY last_number").fetchall() == [(1, None), (1, 2)]


def test_series_of_different_years_stay_apart_whatever_the_scan_order():
    db = _db()
    _index(db, _file("/Doctor.Who.S01E01.mkv"))
    _index(
        db,
        _file("/Doctor.Who.S01E01.mkv"),
        _file("/Doctor.Who.1963.S01E01.mkv"),
        _file("/Doctor.Who.2005.S01E01.mkv"),
    )
    assert db.execute("SELECT title, year FROM series ORDER BY id").fetchall() == [
        ("Doctor Who", 1963),  # the series without a year took the first year seen
        ("Doctor Who", 2005),
    ]


def test_a_locked_file_is_no_longer_to_review():
    db = _db()
    _index(db, _file("/Films/test5.mkv", fingerprint="f1"))
    media_id = db.execute("SELECT id FROM media").fetchone()[0]
    db.execute("INSERT INTO movie (media_id, title, sort_title, locked) VALUES (?, 'Real', 'real', 1)", (media_id,))
    _index(db, _file("/Films/test6.mkv", fingerprint="f1"))
    assert db.execute("SELECT to_review FROM media").fetchone() == (0,)


def test_a_path_the_stream_route_refuses_is_to_review():
    db = _db()
    assert _index(db, _file(r"/Films/AC\DC (1990).mkv")) == CatalogueChanges(to_review=1)
    assert _movies(db) == []
