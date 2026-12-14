"""Playback resume (#123): every rule of docs/daemon/progress.md (#296), offline.

A fake player drives the daemon on /ws/player with an injected clock, over a local folder holding a
movie, an episode and a file to review. The progress is read back through the API, and from the
table where only it can tell (another profile, a deleted file).
"""

import sqlite3
from contextlib import closing, contextmanager
from datetime import UTC, datetime

import pytest
from authed import LOCAL, LOCAL_HEADERS, authed
from test_profiles import phone

from mediad.api.app import create_app
from mediad.db import open_database
from mediad.profiles.progress import ProgressRecorder

DURATION = 600_000  # ms, ten minutes: watched from 540 000
NONE = {"resume_position_ms": None, "duration_ms": None, "watched": False}


def _resume(position_ms: int | None, duration_ms: int | None = DURATION, watched: bool = False) -> dict:
    return {"resume_position_ms": position_ms, "duration_ms": duration_ms, "watched": watched}


class Clock:
    """The clock of the saves: the test moves it, so ten seconds pass at once."""

    def __init__(self) -> None:
        self.now = 1000.0

    def __call__(self) -> float:
        return self.now


class Player:
    """The desktop app as the daemon sees it. Each report returns once the daemon handled it: the
    progress is saved before the event of the report goes out on /ws/events, which this reads."""

    def __init__(self, ws, events) -> None:
        self.ws, self.events = ws, events

    def wait(self, event: str) -> None:
        while (got := self.events.receive_json()["type"]) != event:
            # A daemon that drops the player would never send `event`: fail instead of hanging.
            assert got != "player.disconnected", f"the player was dropped while waiting for {event}"

    def send(self, report: dict, event: str) -> None:
        self.ws.send_json(report)
        self.wait(event)

    def start(self, media_id: int | str | None, duration_ms: int = DURATION) -> None:
        media_id = None if media_id is None else str(media_id)  # the player sends the id as text
        report = {"type": "started", "media_id": media_id, "title": "x", "kind": "movie", "duration_ms": duration_ms}
        self.send(report, "playback.started")

    def position(self, position_ms: int, duration_ms: int = DURATION) -> None:
        report = {"type": "position", "position_ms": position_ms, "duration_ms": duration_ms, "playing": True}
        self.send(report, "playback.position")

    def pause(self, position_ms: int) -> None:
        self.send({"type": "paused", "position_ms": position_ms}, "playback.paused")

    def stop(self, position_ms: int, reason: str = "stopped") -> None:
        self.send({"type": "stopped", "reason": reason, "position_ms": position_ms}, "playback.stopped")


@contextmanager
def _player(client):
    """A registered player; leaving the block disconnects it, and returns once the daemon noticed."""
    with client.websocket_connect("/ws/events", headers=LOCAL_HEADERS) as events:
        with client.websocket_connect("/ws/player", headers=LOCAL_HEADERS) as ws:
            player = Player(ws, events)
            player.wait("player.connected")
            yield player
        player.wait("player.disconnected")


@contextmanager
def _daemon(db_path, clock):
    """Entered, so the player and the events share one event loop, as under uvicorn."""
    with authed(create_app(LOCAL, clock=clock, db_path=db_path)) as client:
        yield client


def _add_library(client, library) -> None:
    """Add the folder as a source: its index runs before the answer comes back."""
    body = {"kind": "local", "url": str(library), "name": "Library", "content": "mixed"}
    assert client.post("/sources", json=body).status_code == 201


def _source(client) -> str:
    return client.get("/sources").json()[0]["id"]


def _index_again(client) -> dict:
    source = _source(client)
    assert client.post(f"/sources/{source}/index").status_code == 202
    return client.get(f"/sources/{source}/index").json()


def _movie(client) -> dict:
    return client.get("/movies").json()["items"][0]  # the only movie of the library


def _episode(client) -> tuple[dict, dict]:
    """The only series, and its only episode."""
    series = client.get("/series").json()["items"][0]
    season = client.get(f"/series/{series['id']}").json()["seasons"][0]
    return series, client.get(f"/seasons/{season['id']}/episodes").json()["items"][0]


def _continue(client) -> list[int]:
    return [item["media_id"] for item in client.get("/continue-watching").json()["items"]]


def _rows(db_path) -> list[tuple]:
    """(profile_id, media_id, position_ms, watched) of every progress row."""
    with closing(sqlite3.connect(db_path)) as db:
        return db.execute(
            "SELECT profile_id, media_id, position_ms, watched FROM progress ORDER BY profile_id, media_id"
        ).fetchall()


@pytest.fixture
def clock():
    return Clock()


@pytest.fixture
def library(tmp_path):
    root = tmp_path / "Library"
    (root / "Show").mkdir(parents=True)
    (root / "Spring (2019).mkv").write_bytes(b"spring")
    (root / "Show" / "Show.S01E02.Two.mkv").write_bytes(b"episode")
    (root / "test5.mkv").write_bytes(b"no rule knows this name")  # to review
    return root


@pytest.fixture
def db_path(tmp_path):
    return tmp_path / "mediad.db"


@pytest.fixture
def client(db_path, clock, library):
    """The daemon with the library indexed and the first profile active."""
    with _daemon(db_path, clock) as client:
        _add_library(client, library)
        assert client.post("/profiles/1/activate").status_code == 200
        yield client


@pytest.fixture
def movie(client) -> int:
    """The media id of the movie."""
    return _movie(client)["media_id"]


# When it is saved


def test_the_position_is_saved_every_ten_seconds_while_playing(client, clock, movie):
    with _player(client) as player:
        player.start(movie)
        player.position(40_000)
        clock.now += 9
        player.position(49_000)
        assert _movie(client)["progress"] == NONE  # 9 s since the start
        clock.now += 1
        player.position(50_000)
        assert _movie(client)["progress"] == _resume(50_000)
        clock.now += 5
        player.position(55_000)
        assert _movie(client)["progress"] == _resume(50_000)  # 5 s since the last save
        clock.now += 5
        player.position(60_000)
        assert _movie(client)["progress"] == _resume(60_000)


def test_a_pause_saves_at_once(client, movie):
    with _player(client) as player:
        player.start(movie)
        player.pause(45_000)
        assert _movie(client)["progress"] == _resume(45_000)


@pytest.mark.parametrize("end", ["stopped", "error", "another media", "player left", "newer player"])
def test_every_way_a_playback_ends_saves_where_it_was(client, movie, end):
    with _player(client) as player:
        player.start(movie)
        player.position(60_000)
        assert _movie(client)["progress"] == NONE  # under ten seconds: only the end saves it
        if end in ("stopped", "error"):
            player.stop(60_000, reason=end)
        elif end == "another media":
            player.start(None)  # a cast replaces it
        elif end == "newer player":
            with client.websocket_connect("/ws/player", headers=LOCAL_HEADERS):
                player.wait("playback.stopped")
    assert _movie(client)["progress"] == _resume(60_000)


def test_the_position_survives_a_restart_of_the_daemon(db_path, clock, library):
    with _daemon(db_path, clock) as client:
        _add_library(client, library)
        client.post("/profiles/1/activate")
        movie = _movie(client)["media_id"]
        with _player(client) as player:
            player.start(movie)
            player.pause(120_000)
    with _daemon(db_path, clock) as client:
        assert _movie(client)["progress"] == _resume(120_000)
        assert _continue(client) == [movie]


@pytest.mark.parametrize("media_id", [None, "999", "abc", "01", "-1", "9" * 20])
def test_nothing_is_saved_for_a_media_outside_the_library(client, db_path, media_id):
    # None is a cast; "01" is not how the catalogue writes media 1; 20 digits overflow SQLite.
    with _player(client) as player:
        player.start(media_id)
        player.pause(60_000)
    assert _rows(db_path) == []


def test_a_player_that_never_says_what_it_plays_saves_nothing(client, clock, db_path):
    with _player(client) as player:
        player.position(60_000)
        clock.now += 10
        player.position(70_000)
    assert _rows(db_path) == []


def test_nothing_is_saved_before_the_tv_chose_a_profile(db_path, clock, library):
    with _daemon(db_path, clock) as client:
        _add_library(client, library)
        with _player(client) as player:
            player.start(_movie(client)["media_id"])
            player.pause(60_000)
        assert _movie(client)["progress"] == NONE
        assert client.get("/continue-watching").json() == {
            "detail": "no profile is active yet: choose one on the TV",
            "code": "no_active_profile",
        }
    assert _rows(db_path) == []


# Which profile


def test_two_profiles_keep_two_positions_for_one_media(client, movie):
    two = client.post("/profiles", json={"name": "Two"}).json()["id"]
    with _player(client) as player:
        player.start(movie)
        player.pause(60_000)
        client.post(f"/profiles/{two}/activate")
        player.start(movie)
        player.pause(300_000)
    assert _movie(client)["progress"] == _resume(300_000)
    client.post("/profiles/1/activate")
    assert _movie(client)["progress"] == _resume(60_000)


def test_a_profile_switch_during_a_playback_saves_to_the_profile_that_started_it(client, clock, db_path, movie):
    two = client.post("/profiles", json={"name": "Two"}).json()["id"]
    with _player(client) as player:
        player.start(movie)
        client.post(f"/profiles/{two}/activate")
        clock.now += 10
        player.position(60_000)  # a regular save
        assert _rows(db_path) == [(1, movie, 60_000, 0)]
        player.pause(70_000)
    assert _rows(db_path) == [(1, movie, 70_000, 0)]
    assert _movie(client)["progress"] == NONE  # profile two, now active, has not played it


@pytest.mark.parametrize("deleted", ["profile", "source"])
def test_a_profile_or_a_file_deleted_during_the_playback_is_no_longer_followed(client, db_path, movie, deleted):
    client.post("/profiles", json={"name": "Two"})
    with _player(client) as player:
        player.start(movie)
        player.pause(60_000)
        if deleted == "profile":
            assert client.delete("/profiles/1").status_code == 204  # profile two becomes active
        else:
            assert client.delete(f"/sources/{_source(client)}").status_code == 204
        assert _rows(db_path) == []
        player.pause(70_000)  # nothing left to attach it to
        player.stop(80_000)
        assert client.get("/player").json()["connected"]  # the playback went on
    assert _rows(db_path) == []


def test_deleting_a_profile_or_a_source_deletes_its_progress(client, db_path, movie):
    two = client.post("/profiles", json={"name": "Two"}).json()["id"]
    with _player(client) as player:
        player.start(movie)
        player.pause(60_000)
        client.post(f"/profiles/{two}/activate")
        player.start(movie)
        player.pause(80_000)
    assert _rows(db_path) == [(1, movie, 60_000, 0), (two, movie, 80_000, 0)]
    assert client.delete(f"/profiles/{two}").status_code == 204
    assert _rows(db_path) == [(1, movie, 60_000, 0)]
    assert client.delete(f"/sources/{_source(client)}").status_code == 204
    assert _rows(db_path) == []


def test_two_profiles_do_not_see_each_other_s_progress_and_a_deletion_keeps_the_other_s(client, movie):
    """#303: the TV and a paired phone read the progress of the active profile only."""
    two = client.post("/profiles", json={"name": "Two"}).json()["id"]
    with _player(client) as player:
        player.start(movie)
        player.pause(60_000)
    readers = (client, phone(client))

    client.post(f"/profiles/{two}/activate")
    for reader in readers:
        assert _continue(reader) == []
        assert _movie(reader)["progress"] == NONE

    client.post("/profiles/1/activate")
    for reader in readers:
        assert _continue(reader) == [movie]
        assert _movie(reader)["progress"] == _resume(60_000)

    assert client.delete(f"/profiles/{two}").status_code == 204
    assert _continue(client) == [movie]
    assert _movie(client)["progress"] == _resume(60_000)


# Rules


@pytest.mark.parametrize(
    ("position_ms", "expected"), [(539_999, _resume(539_999)), (540_000, _resume(None, watched=True))]
)
def test_from_90_percent_the_media_is_watched_and_starts_over(client, movie, position_ms, expected):
    with _player(client) as player:
        player.start(movie)
        player.pause(position_ms)
    assert _movie(client)["progress"] == expected


def test_a_media_played_to_its_end_is_watched_even_without_a_duration(client, movie):
    with _player(client) as player:
        player.start(movie, duration_ms=0)
        player.stop(50_000, reason="ended")
    assert _movie(client)["progress"] == _resume(None, duration_ms=None, watched=True)
    assert _continue(client) == []


@pytest.mark.parametrize(("position_ms", "resume_ms"), [(29_999, None), (30_000, 30_000)])
def test_no_resume_point_in_the_first_30_seconds(client, movie, position_ms, resume_ms):
    with _player(client) as player:
        player.start(movie)
        player.pause(position_ms)
    assert _movie(client)["progress"] == _resume(resume_ms)


def test_stopping_in_the_first_seconds_clears_an_older_resume_point(client, movie):
    with _player(client) as player:
        player.start(movie)
        player.pause(300_000)
        player.start(movie)  # « Start over »
        player.stop(10_000)
    assert _movie(client)["progress"] == _resume(None)
    assert _continue(client) == []


@pytest.mark.parametrize("early", ["error", "player left", "pause", "regular save"])
def test_an_error_a_pause_or_a_regular_save_in_the_first_seconds_keeps_an_older_resume_point(
    client, clock, movie, early
):
    # A source that is down, a file that does not open or a player that crashes right after `started`
    # is a failure, not a choice: the profile keeps its place.
    with _player(client) as player:
        player.start(movie)
        player.pause(300_000)
        player.start(movie)
        if early == "error":
            player.stop(0, reason="error")
        elif early == "pause":
            player.pause(10_000)
        elif early == "regular save":
            clock.now += 10
            player.position(10_000)
        assert _movie(client)["progress"] == _resume(300_000)
    assert _movie(client)["progress"] == _resume(300_000)  # a player that leaves stops with an error too
    assert _continue(client) == [movie]


def test_an_unknown_duration_keeps_the_last_one_and_delays_the_watched_mark(client, movie):
    with _player(client) as player:
        player.start(movie)
        player.pause(50_000)
        player.start(movie, duration_ms=0)  # this time the player does not know the duration
        player.pause(570_000)
        assert _movie(client)["progress"] == _resume(570_000)  # kept; 95 % of an unknown length is not watched
        player.position(571_000, duration_ms=DURATION)  # now it knows
        player.pause(572_000)
    assert _movie(client)["progress"] == _resume(None, watched=True)


def test_a_watched_media_stays_watched_and_gets_a_resume_point_again(client, movie):
    with _player(client) as player:
        player.start(movie)
        player.stop(DURATION, reason="ended")
        assert _movie(client)["progress"] == _resume(None, watched=True)
        player.start(movie)  # watched again, stopped in the middle
        player.pause(40_000)
    assert _movie(client)["progress"] == _resume(40_000, watched=True)
    assert _continue(client) == [movie]


def test_a_renamed_or_missing_file_keeps_its_progress(client, db_path, library, movie):
    with _player(client) as player:
        player.start(movie)
        player.pause(120_000)

    (library / "Spring (2019).mkv").rename(library / "Spring.2019.1080p.mkv")
    assert _index_again(client)["renamed"] == 1
    renamed = _movie(client)
    assert (renamed["media_id"], renamed["progress"]) == (movie, _resume(120_000))

    (library / "Spring.2019.1080p.mkv").unlink()
    assert _index_again(client)["deleted"] == 1
    assert client.get("/movies").json()["items"] == []
    assert _continue(client) == []  # a missing file is not offered
    assert _rows(db_path) == [(1, movie, 120_000, 0)]  # but kept

    (library / "Spring.2019.1080p.mkv").write_bytes(b"spring")  # the drive is back
    _index_again(client)
    assert _continue(client) == [movie]


def test_a_failed_save_is_logged_and_tried_again_at_the_next_one(caplog):
    db = open_database(None)
    db.execute("INSERT INTO source (kind, url, name, content) VALUES ('local', '/films', 'Films', 'movies')")
    db.execute("INSERT INTO media (source_id, path, size, added_at) VALUES (1, '/a.mkv', 1, '2026-11-26')")
    db.execute("UPDATE active_profile SET profile_id = 1")
    recorder = ProgressRecorder(db, clock=lambda: 0.0)
    recorder.listen("playback.started", {"media_id": "1", "title": "A", "kind": "movie", "duration_ms": DURATION})
    db.execute("PRAGMA query_only = ON")  # every write fails, as on a full disk
    recorder.listen("playback.paused", {"position_ms": 40_000})  # no exception: the playback goes on
    assert "progress of media 1 not saved" in caplog.text
    db.execute("PRAGMA query_only = OFF")
    recorder.listen("playback.paused", {"position_ms": 50_000})
    assert db.execute("SELECT position_ms FROM progress").fetchall() == [(50_000,)]


def test_a_time_too_large_to_save_is_ignored_and_the_events_go_on(client, movie):
    too_large = 2**63  # SQLite holds at most 2**63 - 1
    with _player(client) as player:
        started = {"type": "started", "media_id": str(movie), "title": "x", "kind": "movie"}
        player.ws.send_json({**started, "duration_ms": too_large})
        player.start(movie)
        player.ws.send_json({"type": "paused", "position_ms": too_large})
        player.pause(60_000)  # reports are handled in order: the two above were ignored
        assert _movie(client)["progress"] == _resume(60_000)
    # Leaving the block read `player.disconnected`: the stream of events was not broken.


# What the API shows


def test_the_catalogue_shows_the_progress_of_the_active_profile(client):
    movie = _movie(client)
    _, episode = _episode(client)
    assert movie["progress"] == NONE
    assert episode["progress"] == NONE
    with _player(client) as player:
        player.start(movie["media_id"])
        player.pause(45_000)
        player.start(episode["media_id"], duration_ms=0)
        player.pause(50_000)
    assert _movie(client)["progress"] == _resume(45_000)
    assert client.get(f"/movies/{movie['id']}").json()["progress"] == _resume(45_000)
    assert _episode(client)[1]["progress"] == _resume(50_000, duration_ms=None)


def test_continue_watching_lists_the_movies_and_episodes_to_resume_last_saved_first(client, db_path):
    movie = _movie(client)
    series, episode = _episode(client)
    review = client.get("/media", params={"to_review": True}).json()["items"][0]
    with _player(client) as player:
        for media_id in (movie["media_id"], episode["media_id"], review["media_id"]):
            player.start(media_id)
            player.pause(60_000)
    saved = client.get("/continue-watching").json()["items"][0]["updated_at"]
    assert datetime.fromisoformat(saved).tzinfo == UTC
    # Two saves can fall in one millisecond: the order is checked on set dates.
    with closing(sqlite3.connect(db_path, isolation_level=None)) as db:
        for media_id, hour in ((movie["media_id"], 10), (episode["media_id"], 11)):
            at = f"2026-11-26T{hour}:00:00.000+00:00"
            db.execute("UPDATE progress SET updated_at = ? WHERE media_id = ?", (at, media_id))

    page = client.get("/continue-watching").json()
    assert (page["total"], page["limit"], page["offset"]) == (2, 50, 0)  # the file to review is left out
    assert page["attribution"] is None  # no TMDB token here: nothing was found there
    assert page["items"] == [
        {
            "kind": "episode",
            "id": episode["id"],
            "title": "Show",
            "year": None,
            "series_id": series["id"],
            "season_number": 1,
            "episode_number": 2,
            "episode_title": "Two",
            "media_id": episode["media_id"],
            "stream_url": episode["stream_url"],
            "progress": _resume(60_000),
            "updated_at": "2026-11-26T11:00:00.000+00:00",
            "poster": None,
        },
        {
            "kind": "movie",
            "id": movie["id"],
            "title": "Spring",
            "year": 2019,
            "series_id": None,
            "season_number": None,
            "episode_number": None,
            "episode_title": None,
            "media_id": movie["media_id"],
            "stream_url": movie["stream_url"],
            "progress": _resume(60_000),
            "updated_at": "2026-11-26T10:00:00.000+00:00",
            "poster": None,
        },
    ]
    second = client.get("/continue-watching", params={"limit": 1, "offset": 1}).json()
    assert ([item["kind"] for item in second["items"]], second["total"]) == (["movie"], 2)
