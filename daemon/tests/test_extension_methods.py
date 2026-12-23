"""The library and player methods of the extensions (#459), called by the fake extension, without Deno."""

import asyncio
import sys
from pathlib import Path

import pytest
from authed import LOCAL, authed, webdav
from dav_mock import flat_share

from mediad.api.app import create_app
from mediad.db import open_database
from mediad.extensions import rpc
from mediad.extensions.methods import daemon_methods
from mediad.extensions.rpc import Channel, Method
from mediad.library.tmdb import ATTRIBUTION
from mediad.playback.player import Playback, PlayerChannel, Volume

FAKE = Path(__file__).with_name("fake_extension.py")
FILES = (
    "Films/The.Matrix.1999.mkv",
    "Films/Alien (1979).mkv",
    "Films/Été 85 (2020).mkv",
    "Series/The Office/Season 1/The.Office.S01E01.mkv",
    "Series/The Office/Season 1/The.Office.S01E02.mkv",
    "Series/The Office/Season 2/The.Office.S02E01.mkv",
)


class Socket:
    """The desktop app, as the player channel sees it."""

    def __init__(self) -> None:
        self.sent: list[dict] = []

    async def send_json(self, command: dict) -> None:
        self.sent.append(command)


@pytest.fixture(scope="module")
def library(tmp_path_factory):
    path = tmp_path_factory.mktemp("library") / "mediad.db"
    client = authed(create_app(LOCAL, db_path=path, webdav_transport=flat_share(*FILES)))
    source = client.post("/sources", json=webdav("http://nas/m")).json()["id"]
    client.post(f"/sources/{source}/index")
    db = open_database(path)
    yield db
    db.close()


def _channel(body, methods, permissions):
    async def main():
        process = await asyncio.create_subprocess_exec(
            sys.executable, str(FAKE), stdin=-1, stdout=-1, stderr=-1, limit=rpc.MAX_LINE + 2
        )
        channel = Channel(process, "org.dvl.fake", list(permissions), methods)
        try:
            return await body(channel)
        finally:
            await channel.close()

    return asyncio.run(main())


def _ask(db, method, params=None, player=None, permissions=("library.read", "player.control")):
    """The answer the extension gets: the result, or the error object."""

    async def body(channel):
        return (await channel.call("ask", {"method": method, "params": params or {}, "count": 1}))[0]

    return _channel(body, daemon_methods(db, player or PlayerChannel()), permissions)


def _playing() -> PlayerChannel:
    player = PlayerChannel()
    player.player = Socket()
    player.playback = Playback(media_id="1", position_ms=10_000, duration_ms=60_000, playing=True)
    player.volume = Volume(level=40, muted=False)
    return player


def _titles(answer: dict) -> list[tuple[str, str]]:
    return [(item["kind"], item["title"]) for item in answer["items"]]


def test_search_by_part_of_a_title_any_case(library):
    found = _ask(library, "library.search", {"query": "MATR"})
    movie_id = library.execute("SELECT id FROM movie WHERE title = 'The Matrix'").fetchone()[0]
    assert found == {"items": [{"kind": "movie", "id": movie_id, "title": "The Matrix", "year": 1999}], "total": 1}
    assert _titles(_ask(library, "library.search", {"query": "éTÉ"})) == [("movie", "Été 85")]
    assert _titles(_ask(library, "library.search", {"query": "the"})) == [
        ("movie", "The Matrix"),
        ("series", "The Office"),
    ]
    assert _titles(_ask(library, "library.search", {"query": "the", "kind": "series"})) == [("series", "The Office")]
    page = _ask(library, "library.search", {"query": "e", "limit": 1, "offset": 1})
    assert (len(page["items"]), page["total"]) == (1, 3)
    assert _ask(library, "library.search", {"query": "%"}) == {"items": [], "total": 0}


def test_a_child_profile_limits_what_an_extension_finds_and_reads(library):
    ids = {
        t: library.execute("SELECT id FROM movie WHERE title = ?", (t,)).fetchone()[0] for t in ("The Matrix", "Alien")
    }
    library.execute("UPDATE movie SET age_rating = 10 WHERE id = ?", (ids["The Matrix"],))
    library.execute("UPDATE movie SET age_rating = 16 WHERE id = ?", (ids["Alien"],))
    library.execute(
        "INSERT INTO profile (id, name, is_child, max_age_rating, created_at) VALUES (9, 'Tom', 1, 10, 'now')"
    )
    library.execute("UPDATE active_profile SET profile_id = 9")
    try:
        # The Office and Été 85 have no rating: hidden from a child, as in the API.
        assert _titles(_ask(library, "library.search", {"query": "e"})) == [("movie", "The Matrix")]
        assert _ask(library, "library.get", {"kind": "movie", "id": ids["The Matrix"]})["title"] == "The Matrix"
        error = _ask(library, "library.get", {"kind": "movie", "id": ids["Alien"]})
        assert error["data"] == {"code": "not_found"}
    finally:
        library.execute("UPDATE active_profile SET profile_id = NULL")
        library.execute("DELETE FROM profile WHERE id = 9")
        library.execute("UPDATE movie SET age_rating = NULL WHERE id IN (?, ?)", tuple(ids.values()))


def test_get_a_movie_and_a_series_without_a_path(library):
    movie_id = library.execute("SELECT id FROM movie WHERE title = 'Alien'").fetchone()[0]
    library.execute("UPDATE movie SET tmdb_id = 348, runtime_ms = 7020000, age_rating = 16 WHERE id = ?", (movie_id,))
    library.execute(
        "INSERT INTO movie_cast (movie_id, position, name, character) VALUES (?, 0, 'S.', 'R.')", (movie_id,)
    )
    assert _ask(library, "library.get", {"kind": "movie", "id": movie_id}) == {
        "kind": "movie",
        "id": movie_id,
        "title": "Alien",
        "year": 1979,
        "overview": None,
        "age_rating": 16,
        "rating": None,
        "genres": [],
        "cast": [{"name": "S.", "character": "R."}],
        "attribution": ATTRIBUTION,
        "runtime_ms": 7020000,
    }
    series_id = library.execute("SELECT id FROM series").fetchone()[0]
    assert _ask(library, "library.get", {"kind": "series", "id": series_id}) == {
        "kind": "series",
        "id": series_id,
        "title": "The Office",
        "year": None,
        "overview": None,
        "age_rating": None,
        "rating": None,
        "genres": [],
        "cast": [],
        "attribution": None,
        "seasons": [{"number": 1, "episode_count": 2}, {"number": 2, "episode_count": 1}],
    }


def test_an_item_whose_file_is_gone_is_not_shown(library):
    movie_id = library.execute("SELECT id FROM movie WHERE title = 'The Matrix'").fetchone()[0]
    missing = "UPDATE media SET status = ? WHERE id = (SELECT media_id FROM movie WHERE id = ?)"
    library.execute(missing, ("missing", movie_id))
    try:
        assert _ask(library, "library.search", {"query": "matrix"}) == {"items": [], "total": 0}
        error = _ask(library, "library.get", {"kind": "movie", "id": movie_id})
        assert error == {"code": -32003, "message": "no such movie", "data": {"code": "not_found"}}
    finally:
        library.execute(missing, ("ok", movie_id))


@pytest.mark.parametrize(
    ("method", "params", "command"),
    [
        ("player.pause", {}, {"type": "pause"}),
        ("player.resume", {}, {"type": "resume"}),
        ("player.stop", {}, {"type": "stop"}),
        ("player.seek", {"position_ms": 5000}, {"type": "seek", "position_ms": 5000}),
        ("player.seek", {"delta_ms": -30_000}, {"type": "seek", "position_ms": 0}),
        ("player.volume", {"delta": 100}, {"type": "volume", "level": 100, "muted": False}),
        ("player.volume", {"muted": True}, {"type": "volume", "level": 40, "muted": True}),
    ],
)
def test_the_player_commands(library, method, params, command):
    player = _playing()
    assert _ask(library, method, params, player) == {"status": "sent"}
    assert player.player.sent == [command]


@pytest.mark.parametrize(
    ("method", "params", "permission"),
    [
        ("library.search", {"query": "alien"}, "library.read"),
        ("library.get", {"kind": "movie", "id": 1}, "library.read"),
        ("player.pause", {}, "player.control"),
        ("player.resume", {}, "player.control"),
        ("player.stop", {}, "player.control"),
        ("player.seek", {"position_ms": 0}, "player.control"),
        ("player.volume", {"level": 0}, "player.control"),
    ],
)
def test_without_the_permission(library, method, params, permission):
    player = _playing()
    others = {"library.read", "player.control"} - {permission}
    error = _ask(library, method, params, player, others)
    assert error == {"code": -32001, "message": "permission denied", "data": {"permission": permission}}
    assert player.player.sent == []


@pytest.mark.parametrize(
    ("method", "params", "reason"),
    [
        ("library.search", {}, "query: Field required"),
        ("library.search", {"query": ""}, "query: "),
        ("library.search", {"query": "a" * 101}, "query: "),
        ("library.search", {"query": "\ud800"}, "query: "),
        ("library.search", {"query": "a", "kind": "song"}, "kind: "),
        ("library.search", {"query": "a", "limit": 51}, "limit: "),
        ("library.search", {"query": "a", "offset": 2**63}, "offset: "),
        ("library.get", {"kind": "movie"}, "id: Field required"),
        ("library.get", {"kind": "movie", "id": 2**63}, "id: "),
        ("player.seek", {}, "give exactly one of position_ms, delta_ms"),
        ("player.seek", {"position_ms": -1}, "position_ms: "),
        ("player.volume", {"level": 101}, "level: "),
        ("player.volume", {"level": 1, "muted": True}, "give exactly one of level, delta, muted"),
    ],
)
def test_wrong_parameters(library, method, params, reason):
    player = _playing()
    error = _ask(library, method, params, player)
    assert error["code"] == -32602 and reason in error["message"], error
    assert player.player.sent == []


@pytest.mark.parametrize("method", ["player.pause", "player.resume", "player.stop", "player.seek", "player.volume"])
def test_no_tv_connected(library, method):
    params = {"player.seek": {"position_ms": 0}, "player.volume": {"level": 1}}.get(method)
    error = _ask(library, method, params)
    assert error == {"code": -32003, "message": "no player is connected", "data": {"code": "player_not_connected"}}


def test_nothing_playing_and_an_unknown_volume(library):
    player = PlayerChannel()
    player.player = Socket()
    error = _ask(library, "player.seek", {"position_ms": 0}, player)
    assert error["data"] == {"code": "nothing_playing"}
    assert _ask(library, "player.volume", {"level": 1}, player)["data"] == {"code": "volume_unknown"}
    assert _ask(library, "player.pause", player=player) == {"status": "sent"}  # as POST /player/pause


def test_an_async_method_does_not_hold_the_next_messages():
    async def body(channel):
        return await channel.call("ask", {"methods": ["slow", "release"]})

    async def main_methods():
        released = asyncio.Event()

        async def slow(params):
            await released.wait()
            return "slow"

        return {"slow": Method(None, slow), "release": Method(None, lambda params: released.set())}

    methods = asyncio.run(main_methods())
    assert _channel(body, methods, ()) == ["slow", None]


def test_an_async_method_that_fails_answers_an_internal_error():
    async def broken(params):
        raise RuntimeError("boom")

    async def body(channel):
        return await channel.call("ask", {"method": "broken", "count": 1})

    assert _channel(body, {"broken": Method(None, broken)}, ()) == [{"code": -32603, "message": "internal error"}]


def test_closing_the_channel_cancels_the_pending_methods():
    seen = []

    async def body(channel):
        started = asyncio.Event()

        async def forever(params):
            started.set()
            try:
                await asyncio.Event().wait()
            finally:
                seen.append("cancelled")

        channel._methods = {"forever": Method(None, forever)}
        asked = asyncio.create_task(channel.call("ask", {"method": "forever", "count": 1}, timeout=30))
        await asyncio.wait_for(started.wait(), 5)
        await channel.close()
        assert seen == ["cancelled"] and not channel._answering
        with pytest.raises(rpc.ExtensionFailed):
            await asked

    _channel(body, {}, ())
