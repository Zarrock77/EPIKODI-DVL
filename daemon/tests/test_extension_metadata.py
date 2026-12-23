"""The metadata extensions (#465): asked after TMDB, checked, written with their notice, never over TMDB data."""

import asyncio
import logging
import socket
import time
from functools import partial
from types import SimpleNamespace

import httpx
import pytest
from authed import LOCAL, authed, webdav
from dav_mock import flat_share
from extension_package import PNG, pack
from tmdb_mock import FakeTmdb

from mediad.api.app import create_app
from mediad.db import open_database
from mediad.extensions.manager import ExtensionError
from mediad.library import enrich, extension_metadata, queries, tmdb
from mediad.library.catalogue import update_catalogue
from mediad.library.index import apply_scan
from mediad.library.webdav import Entry

ONE, TWO = "org.dvl.test.one", "org.dvl.test.two"
FILM = "Films/Nothing Like It 2001.mkv"  # unknown to the fake TMDB, like the series
SHOW = "Series/Unknown Show/Season 1/Unknown.Show.S01E01.mkv"


def _candidate(**changes) -> dict:
    return {"title": "Nothing Like It", "year": 2001, "overview": "Given."} | changes


def _db(*files: str, extensions=(ONE,), type_="metadata", permissions=("library.write", "network:img.example.org")):
    """A library of `files`, indexed but not enriched, and the installed extensions."""
    db = open_database(None)
    db.execute("INSERT INTO source (kind, url, name, content) VALUES ('webdav', 'http://nas/m', 'NAS', 'mixed')")
    apply_scan(db, "1", [Entry(path=f"/{f}", is_dir=False, size=1, mtime="t", fingerprint=f) for f in files])
    update_catalogue(db, "1")
    for i, id_ in enumerate(extensions):
        _add(db, id_, i, type_, permissions)
    return db


def _add(db, id_: str, position: int, type_="metadata", permissions=("library.write",), missed=0) -> None:
    """Installs `id_`, the `position`-th to be installed; `missed` is its `titles_missed`."""
    db.execute(
        "INSERT INTO extension (id, name, version, type, api_version, author, path, state, installed_at, "
        "titles_missed) VALUES (?, ?, '1.0.0', ?, 1, 'DVL', '', 'running', ?, ?)",
        (id_, f"Extension {id_[-3:]}", type_, str(position), missed),
    )
    db.executemany("INSERT INTO extension_permission VALUES (?, ?, 'now')", [(id_, p) for p in permissions])


class Extensions:
    """`ExtensionManager.call`, with the answer of each extension: a dict, or an exception to raise."""

    def __init__(self, **answers) -> None:
        self.answers = {ONE: answers.get("one"), TWO: answers.get("two")}
        self.calls: list[tuple[str, str, str]] = []

    async def __call__(self, extension_id: str, method: str, params: dict):
        assert method == "metadata.search" and params["language"] == "fr-FR"
        self.calls.append((extension_id[-3:], params["kind"], params["title"]))
        answer = self.answers[extension_id]
        if isinstance(answer, Exception):
            raise answer
        return {"candidates": []} if answer is None else answer


def _find(db, call, title="Nothing Like It", year=2001) -> tmdb.Details | None:
    return asyncio.run(extension_metadata.find(db, call, "fr-FR", "movie", title, year))


def _enrich(db, call, fake: FakeTmdb | None) -> SimpleNamespace:
    api = fake and tmdb.Tmdb(httpx.Client(transport=fake.transport), "token")
    progress = SimpleNamespace(matched=0, not_found=0, left=0)
    ask = partial(extension_metadata.find, db, call, "fr-FR")
    asyncio.run(enrich.enrich_source(db, "1", api, ask, progress, "2027-01-01T00:00:00+00:00", ""))
    return progress


def _movies(db) -> list[tuple]:
    return db.execute(
        "SELECT title, match, overview, metadata_extension, attribution FROM movie ORDER BY id"
    ).fetchall()


# The answer of an extension


@pytest.mark.parametrize(
    "changes",
    [
        {"title": ""},
        {"title": "x" * 201},
        {"year": "2001"},
        {"year": 1500},
        {"overview": "x" * 2001},
        {"overview": "a‮b"},
        {"age_rating": 7},
        {"rating": 11},
        {"rating": float("nan")},
        {"genres": ["Drama"] * 11},
        {"genres": [""]},
        {"cast": [{"name": "Ann"}] * 21},
        {"cast": [{"name": "Ann", "photo": "https://img.example.org/a.png"}]},
        {"poster": "http://img.example.org/a.png"},  # not https
        {"poster": "https://other.example.org/a.png"},  # a host that was not accepted
        {"poster": "https://img.example.org@evil.org/a.png"},
        {"tmdb_id": 348},  # an unknown field
    ],
)
def test_a_refused_candidate_is_skipped_and_the_next_one_taken(changes, caplog):
    good = _candidate(overview="Good.")
    call = Extensions(one={"candidates": [_candidate(**changes), good, "not a candidate"]})
    assert _find(_db(), call).overview == "Good."
    assert f"extension {ONE}: a candidate is skipped, wrong ['{next(iter(changes))}']" in caplog.text


@pytest.mark.parametrize(
    "answer",
    [
        "a text",
        {},
        {"candidates": [_candidate()] * 11},
        {"candidates": [_candidate()], "attribution": "x" * 201},
        {"candidates": [_candidate()], "more": 1},
    ],
)
def test_an_answer_that_is_not_a_list_of_candidates_is_not_used(answer):
    db = _db(extensions=(ONE, TWO))
    call = Extensions(one=answer, two={"candidates": [_candidate(overview="Second.")]})
    assert _find(db, call).overview == "Second."  # the next extension is asked
    assert db.execute("SELECT titles_missed FROM extension").fetchall() == [(0,), (0,)]


def test_the_year_rule_is_the_one_of_tmdb():
    years = lambda *y: Extensions(one={"candidates": [_candidate(year=n, overview=str(n)) for n in y]})  # noqa: E731
    assert _find(_db(), years(2021, 2002, 2001)).overview == "2001"
    assert _find(_db(), years(2021, 2002)).overview == "2002"  # a year off
    assert _find(_db(), years(2021, None)) is None  # a remake, and a candidate that does not say
    assert _find(_db(), years(2021, 2001), year=None).overview == "2021"  # no year in the file name: the first


def test_every_field_is_read_and_the_notice_names_the_extension_without_one_of_its_own():
    given = _candidate(age_rating=12, rating=7, genres=["Drama"], poster="https://img.example.org/a.png",
                       cast=[{"name": "Ann", "character": "Eve"}, {"name": "Bob"}])  # fmt: skip
    details = _find(_db(), Extensions(one={"candidates": [given], "attribution": "Data from Films."}))
    assert details == tmdb.Details(
        tmdb_id=None,
        overview="Given.",
        age_rating=12,
        rating=7,
        genres=["Drama"],
        cast=[("Ann", "Eve"), ("Bob", None)],
        poster_url="https://img.example.org/a.png",
        extension_id=ONE,
        attribution="Data from Films.",
    )
    details = _find(_db(), Extensions(one={"candidates": [given]}))
    assert details.attribution == "Information given by the extension Extension one."


# Who is asked


@pytest.mark.parametrize(
    "extension", [{"permissions": ("library.read", "library.add")}, {"type_": "source"}, {"extensions": ()}]
)
def test_only_a_metadata_extension_that_holds_library_write_is_asked(extension):
    db = _db(FILM, **extension)
    call = Extensions(one={"candidates": [_candidate()]})
    progress = _enrich(db, call, FakeTmdb())
    assert call.calls == [] and (progress.matched, progress.not_found) == (0, 1)
    assert _movies(db) == [("Nothing Like It", "none", None, None, None)]
    db.execute("UPDATE extension SET titles_missed = 1")
    assert not extension_metadata.ask_again(db, ONE)


def test_an_extension_that_fails_is_skipped_and_misses_what_no_other_knows(caplog):
    db = _db(FILM, "Films/Late Film 1999.mkv", extensions=(ONE, TWO))
    call = Extensions(one=ExtensionError(502, "source_unreachable", "it did not answer"), two={
        "candidates": [_candidate()]})  # fmt: skip
    progress = _enrich(db, call, FakeTmdb())
    assert [c[0] for c in call.calls] == ["one", "two", "one", "two"]  # the run goes on
    assert (progress.matched, progress.not_found, progress.left) == (1, 1, 0)
    assert [m[:2] for m in _movies(db)] == [("Nothing Like It", "auto"), ("Late Film", "none")]
    assert db.execute("SELECT titles_missed FROM extension ORDER BY id").fetchall() == [(1,), (0,)]
    assert caplog.text.count("misses titles") == 1

    db = _db(FILM, extensions=(ONE, TWO))
    _enrich(db, call, FakeTmdb())
    assert db.execute("SELECT titles_missed FROM extension").fetchall() == [(0,), (0,)]  # the other one knew it


def test_an_extension_installed_during_a_search_is_asked_for_its_title():
    db = _db(FILM)
    call = Extensions(two={"candidates": [_candidate()]})

    async def search(extension_id: str, method: str, params: dict):
        if not call.calls:  # TWO is installed while ONE is asked
            _add(db, TWO, 1, missed=1)
            assert extension_metadata.ask_again(db, TWO)
        return await call(extension_id, method, params)

    _enrich(db, search, FakeTmdb())
    assert [c[0] for c in call.calls] == ["one", "one", "two"]
    assert _movies(db)[0][1:4] == ("auto", "Given.", TWO)


def test_an_extension_that_starts_again_during_a_search_is_asked_again():
    db = _db(FILM, extensions=(ONE, TWO))
    call = Extensions(one=ExtensionError(502, "source_unreachable", "it did not answer"))

    async def search(extension_id: str, method: str, params: dict):
        if extension_id == TWO and isinstance(call.answers[ONE], Exception):  # ONE starts while TWO is asked
            call.answers[ONE] = {"candidates": [_candidate()]}
            assert not extension_metadata.ask_again(db, ONE)  # its miss is not written yet
        return await call(extension_id, method, params)

    _enrich(db, search, FakeTmdb())
    assert [c[0] for c in call.calls] == ["one", "two", "one"]
    assert _movies(db)[0][1:4] == ("auto", "Given.", ONE)
    assert db.execute("SELECT titles_missed FROM extension ORDER BY id").fetchall() == [(0,), (0,)]


# The enrichment run


def test_what_tmdb_knows_is_never_asked_to_an_extension():
    db = _db("Films/Alien (1979).mkv", FILM, SHOW)
    call = Extensions(one={"candidates": [_candidate(year=None)], "attribution": "Data from Films."})
    progress = _enrich(db, call, FakeTmdb())
    assert call.calls == [("one", "movie", "Nothing Like It"), ("one", "series", "Unknown Show")]
    assert (progress.matched, progress.not_found, progress.left) == (2, 1, 0)  # a film without its year is not taken
    assert [m[1:4] for m in _movies(db)] == [("auto", "In space, no one can hear you scream.", None),
                                             ("none", None, None)]  # fmt: skip
    series = db.execute("SELECT match, overview, tmdb_id, metadata_extension, attribution FROM series").fetchall()
    assert series == [("auto", "Given.", None, ONE, "Data from Films.")]


def test_a_locked_item_is_never_asked_nor_overwritten():
    db = _db(FILM, SHOW)
    for table in ("movie", "series"):
        db.execute(f"UPDATE {table} SET locked = 1, overview = 'Mine', match = 'none'")
    call = Extensions(one={"candidates": [_candidate()]})
    db.execute("UPDATE extension SET titles_missed = 1")
    assert extension_metadata.ask_again(db, ONE)
    _enrich(db, call, FakeTmdb())
    assert call.calls == []
    assert _movies(db) == [("Nothing Like It", "none", "Mine", None, None)]
    assert db.execute("SELECT match, overview FROM series").fetchall() == [("none", "Mine")]


def test_tmdb_down_leaves_the_titles_to_the_next_run():
    db, call, fake = _db(FILM), Extensions(one={"candidates": [_candidate()]}), FakeTmdb()
    fake.down = True
    with pytest.raises(tmdb.TmdbUnavailable):
        _enrich(db, call, fake)
    assert call.calls == [] and _movies(db)[0][1] is None


def test_without_tmdb_the_extensions_are_asked_and_an_unknown_title_waits_for_it():
    db = _db(FILM, "Films/Alien (1979).mkv", SHOW)
    progress = _enrich(db, Extensions(one={"candidates": [_candidate()]}), None)
    assert (progress.matched, progress.not_found, progress.left) == (2, 0, 1)
    assert [m[:2] for m in _movies(db)] == [("Nothing Like It", "auto"), ("Alien", None)]
    assert enrich.count_pending(db, "1") == 1
    _enrich(db, Extensions(), FakeTmdb())  # a token was added since: TMDB knows it, and keeps the other as it is
    assert [m[2:4] for m in _movies(db)] == [("Given.", ONE), ("In space, no one can hear you scream.", None)]


def test_the_notice_stays_with_the_data_after_a_rename():
    db = _db(FILM)
    _enrich(db, Extensions(one={"candidates": [_candidate()], "attribution": "Data from Films."}), FakeTmdb())
    db.execute("UPDATE movie SET match = NULL")  # what a rename does until the next run
    (movie_id,) = db.execute("SELECT id FROM movie").fetchone()
    assert {"Given.", "Data from Films."} < set(queries.movie_row(db, movie_id))


def test_the_titles_marked_not_found_are_pending_again_once():
    db = _db(FILM, SHOW)
    _enrich(db, Extensions(), FakeTmdb())
    assert enrich.count_pending(db, "1") == 0
    assert not extension_metadata.ask_again(db, ONE)  # it answered for every title
    db.execute("UPDATE extension SET titles_missed = 1")
    assert extension_metadata.ask_again(db, ONE) and enrich.count_pending(db, "1") == 2
    assert not extension_metadata.ask_again(db, ONE)


# In the daemon, with a real extension


def _wait(client, movie: str, match: str) -> dict:
    """The details of `movie` once its `match` is this one."""
    for _ in range(300):
        item = next(m for m in client.get("/movies").json()["items"] if m["title"] == movie)
        detail = client.get(f"/movies/{item['id']}").json()
        if detail["match"] == match:
            return detail
        time.sleep(0.05)
    raise AssertionError(detail)


def _install(client, folder, **changes) -> str:
    with pack(folder, "metadata", **changes).open("rb") as package:
        installed = client.post(
            "/extensions",
            files={"package": ("metadata.dvlx", package, "application/zip")},
            data={"permissions": changes.get("permissions", ["library.write", "network:videos.example.org"])},
        )
    assert installed.status_code == 201, installed.text
    return installed.json()["id"]


@pytest.mark.parametrize("token", ["token", None])
def test_a_film_unknown_to_tmdb_gets_its_information_from_an_extension(tmp_path, deno, monkeypatch, caplog, token):
    real = socket.getaddrinfo

    def resolve(host, *args, **kwargs):
        public = [(2, 1, 6, "", ("93.184.216.34", 443))]
        return public if host == "videos.example.org" else real(host, *args, **kwargs)

    monkeypatch.setattr(socket, "getaddrinfo", resolve)
    fake = FakeTmdb()

    def answer(request: httpx.Request) -> httpx.Response:
        if request.url.host == "videos.example.org":
            return httpx.Response(200, content=PNG, headers={"content-type": "image/png"})
        return fake.transport.handle_request(request)

    files = [FILM, SHOW, "Films/Alien (1979).mkv"]
    app = create_app(
        LOCAL,
        tmdb_token=token,
        db_path=tmp_path / "data" / "mediad.db",
        deno=deno,
        webdav_transport=httpx.MockTransport(lambda request: flat_share(*files).handle_request(request)),
        tmdb_transport=httpx.MockTransport(answer),
    )
    unknown = "none" if token else None
    with caplog.at_level(logging.INFO), authed(app) as client:
        source = client.post("/sources", json=webdav("http://nas/m")).json()["id"]
        _install(client, tmp_path, id="org.dvl.test.powerless", permissions=[])  # without library.write
        client.post(f"/sources/{source}/index")
        assert _wait(client, "Nothing Like It", unknown)["attribution"] is None

        extension = _install(client, tmp_path)  # the titles nobody knew are asked again, without an index run
        film = _wait(client, "Nothing Like It", "auto")
        assert (film["overview"], film["age_rating"], film["rating"]) == ("A film from the extension.", 12, 7.5)
        assert film["genres"] == ["Drama"]
        assert film["cast"] == [{"name": "Ann Actor", "character": "Herself"},
                                {"name": "Bob Player", "character": None}]  # fmt: skip
        assert film["attribution"] == "Data from Example Films."
        for _ in range(100):  # the poster is downloaded after the run
            if client.get(film["poster_large"]).status_code == 200:
                break
            time.sleep(0.05)
        assert client.get(film["poster_large"]).content == PNG
        page = client.get("/series").json()
        assert page["attribution"] is None  # a page gives the notice of TMDB only
        [show] = page["items"]
        show = client.get(f"/series/{show['id']}").json()
        assert (show["overview"], show["attribution"]) == ("A show from the extension.", "Data from Example Films.")
        alien = _wait(client, "Alien", "auto" if token else None)
        assert alien["attribution"] == (tmdb.ATTRIBUTION if token else None)
        assert client.get("/movies").json()["attribution"] == alien["attribution"]
        progress = client.get(f"/sources/{source}/index").json()["enrichment"]
        assert (progress["state"], progress["left"]) == (("done", 0) if token else ("no_token", 1))

        client.post(f"/extensions/{extension}/stop")
        files.append("Films/Late Film 1999.mkv")
        client.post(f"/sources/{source}/index")
        assert _wait(client, "Late Film", unknown)["overview"] is None
        client.post(f"/extensions/{extension}/start")  # it missed this title: asked again
        assert _wait(client, "Late Film", "auto")["overview"] == "Found later."

        assert client.delete(f"/extensions/{extension}").status_code == 204
        film = _wait(client, "Nothing Like It", "auto")  # the data stays, and its notice with it
        assert (film["overview"], film["attribution"]) == ("A film from the extension.", "Data from Example Films.")
        assert "powerless misses" not in caplog.text
