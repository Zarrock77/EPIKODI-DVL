"""Playback events sent to the extensions (#460): the manager with the fake child of the protocol tests."""

import asyncio
import sys
from pathlib import Path

import pytest
from extension_package import build, manifest

from mediad.db import open_database
from mediad.extensions import manager as manager_module
from mediad.extensions import rpc
from mediad.extensions.manager import ExtensionManager
from mediad.playback.player import Playback

FAKE = Path(__file__).with_name("fake_extension.py")
READER, OTHER = "org.dvl.reader", "org.dvl.other"
STARTED = {"media_id": "42", "title": "Spring", "kind": "movie", "duration_ms": 464000}
EVENTS = [
    ("playback.started", STARTED),
    ("playback.paused", {"position_ms": 1500}),
    ("playback.resumed", {"position_ms": 1500}),
    ("playback.stopped", {"reason": "stopped", "position_ms": 2000}),
]


@pytest.fixture
def run(tmp_path, monkeypatch):
    """`run(body)`: `body(manager, install, now)` on a manager whose extensions are the fake child.

    `install(id, *permissions)` installs and starts one; `now[0]` is what the player plays.
    """

    async def no_check(*_):
        pass

    monkeypatch.setattr(ExtensionManager, "_check_imports", no_check)
    monkeypatch.setattr(manager_module, "launch_command", lambda *_: ([sys.executable, str(FAKE)], None))

    def run(body):
        now, states = [None], []

        async def main():
            db = open_database(None)
            publish = lambda type_, **fields: states.append((fields["extension_id"], fields["state"]))  # noqa: E731
            manager = ExtensionManager(db, tmp_path, Path(sys.executable), publish, playing=lambda: now[0])

            async def install(extension_id, *permissions):
                package = build(tmp_path, manifest(id=extension_id, permissions=list(permissions)))
                await manager.install(package, list(permissions))

            try:
                await body(manager, install, now)
            finally:
                await manager.shutdown()
                db.close()
                assert asyncio.all_tasks() == {asyncio.current_task()}  # no writer or reader left behind
            return states

        return asyncio.run(main())

    return run


async def received(manager, extension_id) -> list:
    await asyncio.sleep(0)  # the writer of the channel goes first
    return [tuple(n) for n in await manager.call(extension_id, "notified")]


def test_the_events_arrive_in_order_with_the_permission_only(run):
    async def body(manager, install, now):
        await install(READER, "playback.read")
        await install(OTHER, "widget")
        for type_, fields in EVENTS:
            if type_ == "playback.started":
                fields = fields | {"artwork": "/images/42"}  # for the apps only
            manager.listen(type_, fields)
        manager.listen("playback.position", {"position_ms": 1, "duration_ms": 2})
        manager.listen("volume", {"level": 1, "muted": False})
        assert await received(manager, READER) == EVENTS
        assert await received(manager, OTHER) == []

    run(body)


@pytest.mark.parametrize(
    ("playback", "expected"),
    [
        (Playback(**STARTED, playing=True, position_ms=900), EVENTS[:1]),
        (Playback(**STARTED, playing=False, position_ms=1500), EVENTS[:2]),
        (Playback(position_ms=900, playing=True), []),  # the player never said what it plays
    ],
)
def test_an_extension_started_while_something_plays_is_told(run, playback, expected):
    async def body(manager, install, now):
        now[0] = playback
        await install(READER, "playback.read")
        assert await received(manager, READER) == expected

    run(body)


def test_an_event_published_during_initialize_is_told_once(run):
    async def body(manager, install, now):
        starting = asyncio.create_task(install(READER, "playback.read"))
        await asyncio.sleep(0)  # it cannot have initialized yet
        now[0] = Playback(**STARTED, playing=True)
        manager.listen("playback.started", STARTED)
        await starting
        assert await received(manager, READER) == EVENTS[:1]

    run(body)


def test_a_stopped_extension_is_told_nothing(run):
    async def body(manager, install, now):
        await install(READER, "playback.read")
        await manager.stop(READER)
        manager.listen(*EVENTS[0])
        await manager.start(READER)
        assert await received(manager, READER) == []

    run(body)


def test_an_extension_that_does_not_read_is_started_again_alone(run, monkeypatch, caplog):
    monkeypatch.setattr(rpc, "SEND_TIMEOUT", 0.5)
    large = STARTED | {"title": "x" * 200_000}  # more than a pipe holds: the write blocks

    async def body(manager, install, now):
        await install(READER, "playback.read")
        await install(OTHER, "playback.read")
        await manager.call(READER, "deaf")
        for sent in range(1, 4):
            manager.listen("playback.started", large)
            assert len(await received(manager, OTHER)) == sent  # the other one is not held
        async with asyncio.timeout(5):
            while manager.get(READER)["failure"] is None or READER not in manager._running:
                await asyncio.sleep(0.05)
        assert manager.get(READER)["failure"]["reason"] == "no_answer"
        assert (manager.get(OTHER)["state"], manager.get(OTHER)["failure"]) == ("running", None)
        assert len(await received(manager, OTHER)) == 3  # still the same process

    run(body)
    assert "it does not read its input (0.5 s)" in caplog.text
