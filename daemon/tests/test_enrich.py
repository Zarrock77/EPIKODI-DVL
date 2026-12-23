"""TMDB enrichment (#99): the client, the job that follows an index run, and the metadata in the API."""

import logging
import sqlite3

import httpx
import pytest
from authed import LOCAL, authed, webdav
from dav_mock import flat_share
from tmdb_mock import FakeTmdb

from mediad import config
from mediad.api.app import create_app
from mediad.db import open_database
from mediad.library import enrich, tmdb
from mediad.library.catalogue import update_catalogue
from mediad.library.index import apply_scan
from mediad.library.webdav import Entry

TOKEN = "secret-read-token"
FILES = (
    "Films/Alien (1979).mkv",
    "Films/Alien.1979.Directors.Cut.mkv",
    "Films/Big Buck Bunny 2008.mp4",
    "Films/Nothing Like It 2001.mkv",
    "Series/Show/Season 1/Show.S01E01.mkv",
    "Series/Show/Season 1/Show.S01E02.mkv",
    "Series/Show/Season 1/Show.S01E09.Extra.mkv",
    "Series/Show/Season 2/Show.S02E01.mkv",
    "Series/Unknown Show/Season 1/Unknown.Show.S01E01.mkv",
)


def _api(fake, language="en-US"):
    return tmdb.Tmdb(httpx.Client(transport=fake.transport), TOKEN, language)


def _app(fake, files=FILES, token=TOKEN, language="en-US"):
    share = {"files": ()}  # adding a source indexes it: empty until the test indexes it
    transport = httpx.MockTransport(lambda request: flat_share(*share["files"]).handle_request(request))
    client = authed(create_app(LOCAL, tmdb_token=token, webdav_transport=transport, tmdb_transport=fake.transport,
                               tmdb_language=language))  # fmt: skip
    source = client.post("/sources", json=webdav("http://nas/m")).json()["id"]
    share["files"] = files
    return client, source, share


def _index(client, source):
    client.post(f"/sources/{source}/index")  # the index and the enrichment have run when it returns
    return client.get(f"/sources/{source}/index").json()


def _movie(client, title, year):
    movie = next(m for m in client.get("/movies").json()["items"] if (m["title"], m["year"]) == (title, year))
    return client.get(f"/movies/{movie['id']}").json()


# The client


def test_the_year_decides_between_several_results_and_every_field_is_read():
    fake = FakeTmdb()
    alien = _api(fake).movie("Alien", 1979)
    assert alien == tmdb.Details(
        tmdb_id=348,  # the second result: the first one is from 2003
        overview="In space, no one can hear you scream.",
        runtime_ms=117 * 60_000,
        age_rating=16,  # "R" in the United States
        rating=8.2,
        poster_path="/alien.jpg",
        backdrop_path="/alien-wide.jpg",
        genres=["Horror", "Science Fiction"],
        cast=[("Sigourney Weaver", "Ripley"), ("Tom Skerritt", "Dallas")],  # billing order
    )
    assert _api(fake).movie("Alien", None).tmdb_id == 2001  # without a year: the first result
    assert _api(fake, "fr-FR").movie("Alien", 1979).age_rating == 12  # the French certification


def test_a_year_that_matches_no_result_is_not_found_rather_than_another_movie():
    fake = FakeTmdb()
    assert _api(fake).movie("Heat", 1986) is None  # only the 1995 film: not that one
    assert _api(fake).movie("Heat", 1996).tmdb_id == 949  # a year off (release dates differ by country)
    assert _api(fake).movie("Heat", None).tmdb_id == 949


def test_malformed_answers_are_skipped():
    fake = FakeTmdb()
    assert _api(fake).movie("Broken", 2001) is None  # results without an id, then details without one


def test_a_short_rate_limit_is_waited_once():
    answers = iter([httpx.Response(429, headers={"Retry-After": "2"}), httpx.Response(200, json={"results": []})])
    slept = []
    api = tmdb.Tmdb(httpx.Client(transport=httpx.MockTransport(lambda r: next(answers))), TOKEN, sleep=slept.append)
    assert api.movie("Alien", 1979) is None
    assert slept == [2]
    long_wait = httpx.MockTransport(lambda r: httpx.Response(429, headers={"Retry-After": "60"}))
    with pytest.raises(tmdb.TmdbUnavailable, match="429"):
        tmdb.Tmdb(httpx.Client(transport=long_wait), TOKEN, sleep=slept.append).movie("Alien", 1979)
    assert slept == [2]  # a long wait stops the run: the next index run asks again


def test_the_token_travels_in_a_header_and_the_language_is_asked():
    fake = FakeTmdb()
    _api(fake, "fr-FR").movie("Alien", 1979)
    for request in fake.requests:
        assert request.headers["authorization"] == f"Bearer {TOKEN}"
        assert TOKEN not in str(request.url)
        assert request.url.params["language"] == "fr-FR"


def test_not_found_and_no_vote():
    fake = FakeTmdb()
    assert _api(fake).movie("Nothing Like It", 2001) is None
    assert fake.calls == ["/search/movie"]  # no details asked for nothing
    assert _api(fake).movie("Big Buck Bunny", 2008).rating is None  # no vote, no rating


def test_tmdb_down_raises_without_the_token():
    fake = FakeTmdb()
    fake.down = True
    with pytest.raises(tmdb.TmdbUnavailable) as raised:
        _api(fake).series("Show", None)
    assert str(raised.value) == "TMDB answered 503"

    def unreachable(request):
        raise httpx.ConnectError("no route", request=request)

    api = tmdb.Tmdb(httpx.Client(transport=httpx.MockTransport(unreachable)), TOKEN)
    with pytest.raises(tmdb.TmdbUnavailable) as raised:
        api.movie("Alien", 1979)
    assert TOKEN not in str(raised.value) and "themoviedb" not in str(raised.value)
    assert not isinstance(raised.value, tmdb.TokenRefused)  # down or unreachable is not a refused token


def test_a_refused_token_is_told_apart_from_tmdb_being_down():
    fake = FakeTmdb()
    fake.refuse_token = True
    with pytest.raises(tmdb.TokenRefused) as raised:  # a TmdbUnavailable too: the callers stop asking
        _api(fake).movie("Alien", 1979)
    assert str(raised.value) == "TMDB refused the token (401)"


def test_a_series_and_its_season_in_one_call():
    fake = FakeTmdb()
    show = _api(fake).series("Show", 2020)
    assert (show.tmdb_id, show.age_rating, show.genres, show.cast) == (77, 16, ["Drama"], [("Ann Actor", "Ann")])
    season = _api(fake).season(77, 1)
    assert season.title == "Season 1" and sorted(season.episodes) == [1, 2]
    assert season.episodes[2].overview is None  # "" is no overview
    assert _api(fake).season(77, 5) is None


@pytest.mark.parametrize(
    ("certification", "age"),
    [("G", 0), ("U", 0), ("PG-13", 12), ("tv-ma", 18), ("6", 10), ("12", 12), ("21", 18), ("", None), ("X", None)],
)
def test_age_ratings(certification, age):
    assert tmdb.age_rating(certification) == age


# The job and the API


def test_indexing_enriches_movies_and_series_without_a_client_call():
    fake = FakeTmdb()
    client, source, _ = _app(fake)
    progress = _index(client, source)
    # found: Alien (both files, one lookup), Big Buck Bunny, Show, its seasons 1 and 2;
    # not found: Nothing Like It, Unknown Show
    assert progress["state"] == "done"
    assert progress["enrichment"] == {"state": "done", "matched": 5, "not_found": 2, "left": 0}

    alien = _movie(client, "Alien", 1979)
    assert alien["overview"].startswith("In space") and alien["runtime_ms"] == 7_020_000
    assert (alien["age_rating"], alien["rating"], alien["match"]) == (16, 8.2, "auto")
    assert alien["genres"] == ["Horror", "Science Fiction"]
    assert alien["cast"][0] == {"name": "Sigourney Weaver", "character": "Ripley"}
    assert alien["attribution"] == tmdb.ATTRIBUTION

    nothing = _movie(client, "Nothing Like It", 2001)
    assert (nothing["match"], nothing["overview"], nothing["genres"], nothing["attribution"]) == (
        "none",
        None,
        [],
        None,
    )


def test_one_lookup_per_title_and_one_call_per_series_and_per_season():
    fake = FakeTmdb()
    client, source, _ = _app(fake)
    _index(client, source)
    assert fake.calls.count("/search/movie") == 3  # the two Alien files share one lookup
    assert fake.calls.count("/movie/348") == 1
    assert fake.calls.count("/search/tv") == 2 and fake.calls.count("/tv/77") == 1
    assert sorted(c for c in fake.calls if "/season/" in c) == ["/tv/77/season/1", "/tv/77/season/2"]


def test_episodes_get_their_details_and_an_unknown_one_keeps_its_file_name():
    fake = FakeTmdb()
    client, source, _ = _app(fake)
    _index(client, source)
    series = client.get("/series").json()["items"]
    show = client.get(f"/series/{next(s['id'] for s in series if s['title'] == 'Show')}").json()
    assert (show["overview"], show["age_rating"], show["match"]) == ("A show.", 16, "auto")
    assert show["attribution"] == tmdb.ATTRIBUTION
    assert [(n["number"], n["title"]) for n in show["seasons"]] == [(1, "Season 1"), (2, "Season 2")]
    episodes = client.get(f"/seasons/{show['seasons'][0]['id']}/episodes").json()
    assert [(e["number"], e["title"], e["air_date"]) for e in episodes["items"]] == [
        (1, "Pilot", "2020-01-10"),
        (2, "Second", "2020-01-17"),
        (9, "Extra", None),  # TMDB has no episode 9: the title read from the file stays
    ]
    assert episodes["attribution"] == tmdb.ATTRIBUTION

    unknown = client.get(f"/series/{next(s['id'] for s in series if s['title'] == 'Unknown Show')}").json()
    assert (unknown["match"], unknown["attribution"]) == ("none", None)
    unknown_episodes = client.get(f"/seasons/{unknown['seasons'][0]['id']}/episodes").json()
    assert unknown_episodes["attribution"] is None


def test_a_second_run_asks_nothing_and_a_new_file_is_enriched_at_the_next_run():
    fake = FakeTmdb()
    client, source, share = _app(fake)
    _index(client, source)
    fake.calls.clear()
    assert _index(client, source)["enrichment"] == {"state": "done", "matched": 0, "not_found": 0, "left": 0}
    assert fake.calls == []  # matched and not found items are not asked again

    share["files"] = (*FILES, "Series/Show/Season 1/Show.S01E03.mkv")
    _index(client, source)
    assert fake.calls == ["/tv/77/season/1"]  # only the season that got a new episode


def test_without_a_token_nothing_is_asked_and_the_library_works():
    fake = FakeTmdb()
    client, source, _ = _app(fake, token=None)
    progress = _index(client, source)
    assert progress["enrichment"]["state"] == "no_token" and progress["enrichment"]["left"] == 5
    assert fake.calls == []
    assert client.get("/movies").json()["total"] == 4


@pytest.mark.parametrize(
    ("env", "shipped", "sent"),
    [
        ({"TMDB_READ_TOKEN": "personal"}, "shipped", "personal"),  # the variable has priority
        ({}, "shipped", "shipped"),  # the token of the executable (ADR 0010)
        ({}, None, None),  # neither: run from the sources, or a build without the secret
    ],
)
def test_tmdb_gets_the_variable_else_the_token_of_the_executable(tmp_path, env, shipped, sent):
    bundled = tmp_path / "bundled_tmdb_token"
    if shipped:
        bundled.write_text(shipped, encoding="utf-8")
    fake = FakeTmdb()
    client, source, _ = _app(fake, token=config.load(env, bundled_token=bundled).tmdb_token)
    enrichment = _index(client, source)["enrichment"]
    if sent is None:
        assert enrichment["state"] == "no_token" and fake.requests == []
    else:
        assert enrichment["state"] == "done"
        assert {request.headers["authorization"] for request in fake.requests} == {f"Bearer {sent}"}


@pytest.mark.parametrize(("token", "expected"), [(None, ("no_token", 5)), (TOKEN, ("idle", 0))])
def test_after_a_restart_only_the_missing_token_is_still_told(tmp_path, token, expected):
    first = authed(create_app(LOCAL, webdav_transport=flat_share(*FILES), db_path=tmp_path / "mediad.db"))
    source = first.post("/sources", json=webdav("http://nas/m")).json()["id"]

    restarted = authed(create_app(LOCAL, tmdb_token=token, db_path=tmp_path / "mediad.db"))

    progress = restarted.get(f"/sources/{source}/index").json()
    assert progress["state"] == "idle"  # no run since
    assert (progress["enrichment"]["state"], progress["enrichment"]["left"]) == expected


def test_tmdb_down_stops_the_run_and_the_next_run_takes_the_rest(caplog):
    fake = FakeTmdb()
    fake.down = True
    client, source, _ = _app(fake)
    with caplog.at_level(logging.INFO):
        progress = _index(client, source)
    assert progress["state"] == "done"  # the index result is kept
    assert progress["enrichment"]["state"] == "unavailable" and progress["enrichment"]["left"] == 5
    assert fake.calls == ["/search/movie"]  # it stopped at the first failure
    assert TOKEN not in caplog.text

    fake.down = False
    assert _index(client, source)["enrichment"]["matched"] == 5


def test_a_refused_token_has_its_own_state_and_a_run_with_a_good_one_takes_the_rest(caplog):
    fake = FakeTmdb()
    fake.refuse_token = True
    client, source, _ = _app(fake)
    with caplog.at_level(logging.INFO):
        progress = _index(client, source)
    assert progress["state"] == "done"  # the index result is kept, and the library works
    assert (progress["enrichment"]["state"], progress["enrichment"]["left"]) == ("token_refused", 5)
    assert fake.calls == ["/search/movie"]  # it stopped at once: every other call would be refused too
    assert client.get("/movies").json()["total"] == 4
    warnings = [r.getMessage() for r in caplog.records if r.levelno >= logging.WARNING]
    assert len(warnings) == 1 and "TMDB refused the token" in warnings[0]
    assert TOKEN not in caplog.text and TOKEN not in str(progress)

    fake.refuse_token = False  # a good token: a newer package, or a personal one
    assert _index(client, source)["enrichment"] == {"state": "done", "matched": 5, "not_found": 2, "left": 0}


def test_a_locked_movie_is_never_overwritten(tmp_path):
    fake = FakeTmdb()
    fake.down = True  # the first run indexes without metadata
    client = authed(create_app(LOCAL, tmdb_token=TOKEN, webdav_transport=flat_share(*FILES),
                               tmdb_transport=fake.transport, db_path=tmp_path / "m.db"))  # fmt: skip
    source = client.post("/sources", json=webdav("http://nas/m")).json()["id"]
    _index(client, source)
    with sqlite3.connect(tmp_path / "m.db") as other:  # the user corrected Alien (#104)
        other.execute("UPDATE movie SET locked = 1, overview = 'Mine' WHERE title = 'Alien'")
    fake.down = False
    fake.calls.clear()
    _index(client, source)
    assert "/movie/348" not in fake.calls
    alien = _movie(client, "Alien", 1979)
    assert (alien["overview"], alien["match"]) == ("Mine", None)


def _db():
    db = open_database(None)
    db.execute("INSERT INTO source (kind, url, name, content) VALUES ('webdav', 'http://nas/m', 'NAS', 'mixed')")
    return db


def _catalogue(db, path, fingerprint):
    apply_scan(db, "1", [Entry(path=path, is_dir=False, size=1, mtime="t1", fingerprint=fingerprint)])
    update_catalogue(db, "1")
    return db.execute("SELECT title, match FROM movie").fetchall()


def test_a_renamed_movie_is_asked_again_only_when_its_title_changes():
    db = _db()
    _catalogue(db, "/Films/Sintel.2010.mkv", "f1")
    db.execute("UPDATE movie SET match = 'none'")
    assert _catalogue(db, "/Films/Sintel (2010).mkv", "f1") == [("Sintel", "none")]  # same title and year
    assert _catalogue(db, "/Films/Spring (2019).mkv", "f1") == [("Spring", None)]  # another movie: asked again


def test_a_rename_during_the_lookup_wins():
    db = _db()
    _catalogue(db, "/Films/Sintel.2010.mkv", "f1")
    (movie_id,) = db.execute("SELECT id FROM movie").fetchone()
    _catalogue(db, "/Films/Spring (2019).mkv", "f1")  # renamed while TMDB answered for Sintel
    enrich._save_movies(db, [movie_id], "Sintel", 2010, tmdb.Details(tmdb_id=45745, overview="Sintel"), "2027-01-01")
    assert db.execute("SELECT title, match, overview FROM movie").fetchall() == [("Spring", None, None)]


def test_the_attribution_stays_with_tmdb_data_after_a_rename(tmp_path):
    fake = FakeTmdb()
    client = authed(create_app(LOCAL, tmdb_token=TOKEN, webdav_transport=flat_share("Films/Alien (1979).mkv"),
                               tmdb_transport=fake.transport, db_path=tmp_path / "m.db"))  # fmt: skip
    source = client.post("/sources", json=webdav("http://nas/m")).json()["id"]
    _index(client, source)
    with sqlite3.connect(tmp_path / "m.db") as other:  # what a rename does until the next enrichment
        other.execute("UPDATE movie SET match = NULL")
    alien = _movie(client, "Alien", 1979)
    assert (alien["match"], alien["overview"][:8], alien["attribution"]) == (None, "In space", tmdb.ATTRIBUTION)


def test_the_lists_carry_the_notice_only_when_the_page_holds_tmdb_data():
    client, source, _ = _app(FakeTmdb())
    _index(client, source)
    # By title: Alien (twice) and Big Buck Bunny are on TMDB, Nothing Like It is not.
    assert client.get("/movies").json()["attribution"] == tmdb.ATTRIBUTION
    assert client.get("/movies", params={"offset": 3}).json()["attribution"] is None
    assert client.get("/series").json()["attribution"] == tmdb.ATTRIBUTION  # Show, then Unknown Show
    assert client.get("/series", params={"offset": 1}).json()["attribution"] is None
