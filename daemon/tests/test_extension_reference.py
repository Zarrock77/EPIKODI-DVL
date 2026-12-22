"""The examples of docs/extensions/api-reference.md (#140), run by Deno against the daemon's methods."""

import asyncio
import logging
import re
from functools import partial
from pathlib import Path

from authed import LOCAL, authed, webdav
from dav_mock import flat_share
from extension_package import EXTENSIONS, pack

from mediad.api.app import create_app
from mediad.db import open_database
from mediad.extensions.manager import ExtensionManager
from mediad.extensions.methods import daemon_methods
from mediad.library import extension_metadata, extension_videos
from mediad.playback.player import Playback, PlayerChannel, Volume

PAGE = Path(__file__).resolve().parents[2] / "docs" / "extensions" / "api-reference.md"
REFERENCE = "org.dvl.test.reference"
FILES = ("Films/Alien (1979).mkv", "Series/The Office/Season 1/The.Office.S01E01.mkv")


class Socket:
    """The desktop app, as the player channel sees it."""

    def __init__(self) -> None:
        self.sent: list[dict] = []

    async def send_json(self, command: dict) -> None:
        self.sent.append(command)


def test_the_page_shows_the_tested_code():
    code = (EXTENSIONS / "reference" / "main.ts").read_text(encoding="utf-8")
    blocks = re.findall(r"```ts\n(.*?)```", PAGE.read_text(encoding="utf-8"), re.DOTALL)
    assert blocks
    for block in blocks:
        assert block in code


def test_every_example_runs(tmp_path, deno, caplog):
    path = tmp_path / "library.db"
    client = authed(create_app(LOCAL, db_path=path, webdav_transport=flat_share(*FILES)))
    source = client.post("/sources", json=webdav("http://nas/m")).json()["id"]
    client.post(f"/sources/{source}/index")
    db = open_database(path)
    player = PlayerChannel()
    permissions = ["library.add", "library.read", "network:videos.example.org", "playback.read", "player.control",
                   "storage", "widget"]  # fmt: skip

    async def main():
        manager = ExtensionManager(db, tmp_path / "data", deno, lambda *_, **__: None, daemon_methods(db, player))
        run = lambda example, id_=REFERENCE: manager.call(id_, "run", {"example": example})  # noqa: E731

        async def card_texts(expected: list[str]) -> None:
            """Wait until the card of the reference starts with the texts `expected`."""
            texts = None
            for _ in range(100):
                widgets = manager.widget_list()
                texts = [b["text"] for b in widgets[0]["blocks"] if b["type"] == "text"] if widgets else None
                if texts == expected:
                    return
                await asyncio.sleep(0.05)
            assert texts == expected

        try:
            await manager.install(pack(tmp_path, "reference"), permissions)
            assert await run("greeting") == {"protocol": "1", "allowed": True, "text": "Hello"}
            assert await run("protocolVersion") == "1"
            assert await run("findSeries") == {"titles": ["The Office"], "total": 1}
            assert await run("describeFirst") == {"title": "Alien", "year": 1979, "genres": [], "attribution": None}
            assert await run("pauseIfPossible") == "not now: player_not_connected"
            await card_texts(["Lyon", "Hello"])
            await manager.widget_action(REFERENCE, "next-city")
            await card_texts(["Paris", "Hello"])

            player.player = Socket()
            player.playback = Playback(media_id="1", position_ms=40_000, duration_ms=60_000, playing=True)
            player.volume = Volume(level=40, muted=False)
            for example in ("pauseResumeStop", "goBack", "quieter"):
                await run(example)
            assert player.player.sent == [
                {"type": "pause"},
                {"type": "resume"},
                {"type": "stop"},
                {"type": "seek", "position_ms": 10_000},
                {"type": "volume", "level": 30, "muted": False},
            ]
            assert await run("pauseIfPossible") == "paused"

            other = "org.dvl.test.reference-read"
            await manager.install(pack(tmp_path, "reference", id=other, permissions=["library.read"]), ["library.read"])
            assert await run("pauseIfPossible", other) == "missing permission player.control"

            videos = await extension_videos.listing(
                partial(manager.call, REFERENCE, "source.list"), REFERENCE, permissions, lambda found: None
            )
            assert [v.id for v in videos] == ["big-buck-bunny", "sintel"]

            asked = {"kind": "movie", "title": "Sintel", "year": 2010, "language": "en-US"}
            [film], notice = await extension_metadata.candidates(db, manager.call, REFERENCE, asked)
            assert (film.title, film.year, film.overview) == ("Sintel", 2010, "Sintel, a film of 2010.")
            assert notice == "Film data from Example Films."

            manager.listen("playback.started", {"media_id": "1", "title": "Alien", "kind": "movie", "duration_ms": 60})
            manager.listen("playback.paused", {"position_ms": 10})
            manager.listen("playback.resumed", {"position_ms": 10})
            manager.listen("playback.stopped", {"reason": "ended", "position_ms": 60})
            for _ in range(100):
                if "stopped: ended 60" in caplog.text:
                    break
                await asyncio.sleep(0.05)
            for line in ("started Alien movie 60", "paused at 10", "resumed at 10", "stopped: ended 60"):
                assert f"extension {REFERENCE}: '{line}'" in caplog.text

            manager.change_settings(REFERENCE, {"greeting": "Bonjour"})
            for _ in range(100):
                if "greeting is now Bonjour" in caplog.text:
                    break
                await asyncio.sleep(0.05)
            assert f"extension {REFERENCE}: 'greeting is now Bonjour'" in caplog.text
            assert (await run("greeting"))["text"] == "Bonjour"
            await card_texts(["Paris", "Bonjour"])  # asked again with the new settings

            await manager.stop(REFERENCE)
            assert (tmp_path / "data" / "extension-data" / REFERENCE / "last-stop.txt").is_file()
        finally:
            await manager.shutdown()

    with caplog.at_level(logging.INFO, logger="mediad.extensions"):
        asyncio.run(main())
    db.close()
