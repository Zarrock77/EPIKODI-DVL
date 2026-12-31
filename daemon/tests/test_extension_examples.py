"""The examples of extensions/examples/ and the steps of docs/extensions/tutorial.md (#141), packed as their
author does and run by Deno."""

import asyncio
import json
import re
from collections.abc import Awaitable, Callable
from datetime import datetime
from pathlib import Path

import pytest
from extension_package import package_files, write_package

from mediad.db import open_database
from mediad.extensions.manager import ExtensionManager
from mediad.extensions.widgets import check

REPOSITORY = Path(__file__).resolve().parents[2]
WATCHED = "org.dvl.example.watched-today"


def december(day: int, hour: int, minute: int = 0) -> int:
    """That time of December 2026, in the time zone of the computer, as `Date.now()` gives it."""
    return int(datetime(2026, 12, day, hour, minute).timestamp() * 1000)


# The entry of the package under test: it runs main.ts with a clock that only the test moves.
CLOCK = """
import { on } from "./dvl.ts";

let time = START;
globalThis.Date = class extends Date {
  static now = () => time;
  constructor() {
    super(time);
  }
};
on("clock", (params) => {
  time = params.time;
});
await import("./main.ts");
""".replace("START", str(december(22, 8)))


class Watched:
    """« Watched today », as the daemon runs it."""

    def __init__(self, folder: Path, deno: Path, files: dict[str, bytes]) -> None:
        self.folder, self.files = folder, files
        self.db = open_database(folder / "library.db")
        self.manager = ExtensionManager(self.db, folder / "data", deno, lambda *_, **__: None)

    async def install(self) -> None:
        manifest = json.loads(self.files["manifest.json"])
        clock = {"clock.js": CLOCK.encode(), "manifest.json": json.dumps(manifest | {"entry": "clock.js"}).encode()}
        package = write_package(self.folder / "watched.dvlx", self.files | clock)
        await self.manager.install(package, manifest["permissions"])

    async def at(self, time: int, event: str | None = None) -> None:
        """The clock goes to `time`, then the extension is told of the playback `event`."""
        await self.manager.call(WATCHED, "clock", {"time": time})
        if event:
            await self.manager.call(WATCHED, f"playback.{event}")

    async def card(self) -> list[str]:
        """What the card shows, once checked as the daemon does."""
        widget = check(await self.manager.call(WATCHED, "widget.render"), self.folder)
        return [block.value if block.type == "value" else block.text for block in widget.blocks]

    async def set_limit(self, minutes: int) -> None:
        before = await self.card()
        self.manager.change_settings(WATCHED, {"limit": minutes})
        for _ in range(100):  # the extension is told, and gives no answer
            if await self.card() != before:
                return
            await asyncio.sleep(0.05)


@pytest.fixture
def run(tmp_path, deno):
    """Installs « Watched today » from its files, runs a scenario on it, then stops everything."""

    def run_(files: dict[str, bytes], scenario: Callable[[Watched], Awaitable[None]]) -> None:
        watched = Watched(tmp_path, deno, files)

        async def main():
            try:
                await watched.install()
                await scenario(watched)
            finally:
                await watched.manager.shutdown()

        asyncio.run(main())
        watched.db.close()

    return run_


def test_watched_today(run):
    async def scenario(tv: Watched) -> None:
        assert await tv.card() == ["Watched today", "0 min", "2 h 0 min left"]
        await tv.at(december(22, 20, 0), "started")
        await tv.at(december(22, 20, 45))
        assert await tv.card() == ["Watched today", "45 min", "1 h 15 min left"]  # while it plays
        await tv.at(december(22, 20, 50), "paused")
        await tv.at(december(22, 21, 0), "resumed")
        await tv.at(december(22, 21, 28), "stopped")
        await tv.at(december(22, 22, 0))
        assert await tv.card() == ["Watched today", "1 h 18 min", "42 min left"]
        await tv.set_limit(78)
        assert await tv.card() == ["Watched today", "1 h 18 min", "You reached your limit"]

        await tv.at(december(22, 23, 0), "started")
        await tv.at(december(22, 23, 5))
        await tv.manager.stop(WATCHED)  # while the video plays: the last 5 minutes are saved
        await tv.manager.start(WATCHED)
        assert await tv.card() == ["Watched today", "1 h 23 min", "You reached your limit"]

        await tv.at(december(22, 23, 50), "started")
        await tv.at(december(23, 0, 20))
        assert await tv.card() == ["Watched today", "20 min", "58 min left"]  # since midnight

    run(package_files(REPOSITORY / "extensions" / "examples" / "watched-today"), scenario)


# --- The tutorial -----------------------------------------------------------------------------


def tutorial_step(number: int) -> dict[str, bytes]:
    """The files of the reader at the end of a step: the last ones the page gave, and the SDK."""
    page = (REPOSITORY / "docs" / "extensions" / "tutorial.md").read_text(encoding="utf-8")
    page = page.partition(f"\n## {number + 1}. ")[0]
    files = {name: text.encode() for name, text in re.findall(r'^```\w+ title="(.+?)"\n(.*?)^```$', page, re.M | re.S)}
    return files | {"dvl.ts": (REPOSITORY / "extensions" / "sdk" / "dvl.ts").read_bytes()}


def test_the_card_of_the_tutorial(run):
    async def scenario(tv: Watched) -> None:
        assert await tv.card() == ["Watched today", "0 min"]

    run(tutorial_step(2), scenario)


def test_the_setting_of_the_tutorial(run):
    async def scenario(tv: Watched) -> None:
        assert await tv.card() == ["Watched today", "0 min", "2 h 0 min left"]
        await tv.set_limit(90)
        assert await tv.card() == ["Watched today", "0 min", "1 h 30 min left"]

    run(tutorial_step(4), scenario)


def test_the_playback_events_of_the_tutorial(run):
    async def scenario(tv: Watched) -> None:
        await tv.at(december(22, 20, 0), "started")
        await tv.at(december(22, 20, 2))
        assert await tv.card() == ["Watched today", "2 min", "1 h 58 min left"]
        await tv.at(december(22, 20, 2), "paused")
        await tv.at(december(22, 20, 9))
        assert await tv.card() == ["Watched today", "2 min", "1 h 58 min left"]

    run(tutorial_step(5), scenario)


def test_the_tutorial_ends_with_the_example():
    assert tutorial_step(7) == package_files(REPOSITORY / "extensions" / "examples" / "watched-today")
