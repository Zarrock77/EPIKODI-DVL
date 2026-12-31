"""The failure policy of the extensions (#472, ADR 0006 section 6): started again after a failure, `failed` at
the third one within 5 minutes, with its reason. The manager runs the fake child of the protocol tests."""

import asyncio
import json
import sys
from datetime import UTC, datetime, timedelta

import pytest
from extension_package import build, manifest

from mediad.db import open_database
from mediad.extensions import manager as manager_module
from mediad.extensions.manager import FAILURE_WINDOW, ExtensionError, ExtensionManager

HELLO = "org.dvl.hello"
CARD = {"refresh_seconds": 900, "blocks": [{"type": "text", "style": "title", "text": "Lyon"}]}


class Daemon:
    """A manager on the fake child, with a fake clock; `events` holds what it publishes."""

    def __init__(self, tmp_path, runtime) -> None:
        self.tmp, self.now, self.events = tmp_path, 0.0, []
        self.db = open_database(None)
        self.manager = ExtensionManager(
            self.db, tmp_path, runtime, lambda type_, **fields: self.events.append(fields), clock=lambda: self.now
        )

    async def install(self) -> None:
        folder = self.manager.data_root / HELLO  # the fake child answers widget.render with this file
        folder.mkdir(parents=True)
        (folder / "card.json").write_text(json.dumps(CARD))
        await self.manager.install(build(self.tmp, manifest(permissions=["widget"])), ["widget"])
        await self.until(lambda: self.manager.widget_list())
        self.events.clear()

    async def crash(self) -> None:
        """End its process, as a crash does, and wait until the daemon saw it."""
        channel = self.manager._running[HELLO]
        with pytest.raises(ExtensionError, match="exited with code 4"):
            await self.manager.call(HELLO, "exit")
        assert channel.process.returncode == 4

    async def until(self, ready) -> None:
        async with asyncio.timeout(10):
            while not ready():
                await asyncio.sleep(0.01)

    async def runs(self) -> None:
        await self.until(lambda: HELLO in self.manager._running)
        assert await self.manager.call(HELLO, "echo", {"x": 1}) == {"x": 1}

    @property
    def state(self) -> str:
        return self.manager.get(HELLO)["state"]


@pytest.fixture
def run(tmp_path, fake_child):
    def run(body) -> None:
        async def main():
            daemon = Daemon(tmp_path, fake_child)
            try:
                await body(daemon)
            finally:
                await daemon.manager.shutdown()
                daemon.db.close()
                assert asyncio.all_tasks() == {asyncio.current_task()}  # no restart left behind

        asyncio.run(main())

    return run


def _launch(monkeypatch, code: str) -> None:
    """The next processes run this Python code instead of the fake child."""
    monkeypatch.setattr(manager_module, "launch_command", lambda *_: ([sys.executable, "-c", code], None))


def test_an_extension_that_fails_once_works_again_by_itself(run):
    async def body(daemon):
        await daemon.install()
        await daemon.crash()
        assert daemon.state == "running"  # for the clients nothing changed: it is on its way back
        assert daemon.manager.widget_list()  # its card stays meanwhile
        await daemon.runs()
        await daemon.until(lambda: not daemon.manager.widget_list()[0]["stale"])
        assert [e for e in daemon.events if "state" in e] == []

        failure = daemon.manager.get(HELLO)["failure"]
        assert (failure["reason"], failure["detail"]) == ("crashed", "it exited with code 4")
        assert datetime.now(UTC) - datetime.fromisoformat(failure["at"]) < timedelta(minutes=1)

    run(body)


def test_the_third_failure_within_5_minutes_stops_it_and_says_why(run):
    async def body(daemon):
        await daemon.install()
        for _ in range(2):
            await daemon.crash()
            await daemon.runs()
            daemon.now += FAILURE_WINDOW / 2 - 1
        await daemon.crash()
        assert daemon.state == "failed"
        assert daemon.manager.widget_list() == []
        [event] = [e for e in daemon.events if "state" in e]
        assert (event["state"], event["failure"]) == ("failed", daemon.manager.get(HELLO)["failure"])
        assert event["failure"]["reason"] == "crashed"
        await asyncio.sleep(0.2)
        assert (daemon.state, daemon.manager._running) == ("failed", {})  # it is not started again

        await daemon.manager.start(HELLO)  # the user does it, and the count starts from zero
        await daemon.crash()
        await daemon.runs()

    run(body)


def test_three_failures_over_a_longer_time_do_not_stop_it(run):
    async def body(daemon):
        await daemon.install()
        for _ in range(4):
            await daemon.crash()
            await daemon.runs()
            daemon.now += FAILURE_WINDOW / 2

    run(body)


def test_a_restart_that_fails_counts_too(run, monkeypatch):
    async def body(daemon):
        await daemon.install()
        _launch(monkeypatch, "raise SystemExit(3)")
        await daemon.crash()
        await daemon.until(lambda: daemon.state == "failed")
        failure = daemon.manager.get(HELLO)["failure"]
        assert failure["reason"] == "crashed" and "exited with code 3" in failure["detail"]
        assert len(daemon.manager._failures[HELLO]) == 3

    run(body)


# The answer of a JavaScript text cut in the middle of an emoji: a lone surrogate.
BROKEN_TEXT = """import json, sys
for line in sys.stdin:
    error = {"code": 1, "message": "boom \\ud83d"}
    print(json.dumps({"jsonrpc": "2.0", "id": json.loads(line)["id"], "error": error}), flush=True)
"""


def test_an_error_text_that_cannot_be_stored_still_ends_failed(run, monkeypatch):
    async def body(daemon):
        await daemon.install()
        _launch(monkeypatch, BROKEN_TEXT)
        await daemon.crash()  # its restarts answer `initialize` with this error
        await daemon.until(lambda: daemon.state == "failed")
        failure = daemon.manager.get(HELLO)["failure"]
        assert (failure["reason"], failure["detail"]) == (
            "cannot_start", "the extension did not start: initialize answered an error (1: boom ?)")  # fmt: skip
        with pytest.raises(ExtensionError, match="boom"):  # a start by the user is told, not a 500
            await daemon.manager.start(HELLO)
        assert daemon.state == "failed"

    run(body)


def test_a_start_by_the_user_that_fails_is_told_at_once(run, monkeypatch):
    async def body(daemon):
        await daemon.install()
        await daemon.manager.stop(HELLO)
        _launch(monkeypatch, "raise SystemExit(3)")
        with pytest.raises(ExtensionError, match="did not start: it exited with code 3"):
            await daemon.manager.start(HELLO)
        assert (daemon.state, daemon.manager.get(HELLO)["failure"]["reason"]) == ("failed", "crashed")
        assert not daemon.manager._restarts

    run(body)


@pytest.mark.parametrize("action", ["stop", "remove", "shutdown"])
def test_a_stop_a_removal_or_the_end_of_the_daemon_win_over_a_restart(run, monkeypatch, action):
    started = []
    spawn = asyncio.create_subprocess_exec

    async def spawned(*args, **kwargs):
        started.append(await spawn(*args, **kwargs))
        return started[-1]

    async def body(daemon):
        await daemon.install()
        _launch(monkeypatch, "import time; time.sleep(60)")  # it never answers `initialize`
        monkeypatch.setattr(asyncio, "create_subprocess_exec", spawned)
        await daemon.crash()
        await daemon.until(lambda: started)
        async with asyncio.timeout(5):  # not the 15 s `initialize` may take
            await (daemon.manager.shutdown() if action == "shutdown" else getattr(daemon.manager, action)(HELLO))
        await asyncio.sleep(0.1)
        [process] = started
        assert process.returncode is not None
        assert daemon.manager._running == {}
        expected = {"stop": ["stopped"], "remove": [], "shutdown": ["running"]}  # running: back at the next start
        assert [e["state"] for e in daemon.manager.list()] == expected[action]

    run(body)


def test_an_extension_that_hangs_at_its_start_holds_no_other(run, monkeypatch):
    async def body(daemon):
        await daemon.install()
        launch = manager_module.launch_command
        _launch(monkeypatch, "import time; time.sleep(60)")
        await daemon.crash()  # its restart hangs
        await asyncio.sleep(0.1)
        monkeypatch.setattr(manager_module, "launch_command", launch)
        async with asyncio.timeout(5):  # not the 15 s `initialize` may take
            await daemon.manager.install(build(daemon.tmp, manifest(id="org.dvl.other", permissions=[])), [])
            await daemon.manager.stop("org.dvl.other")

    run(body)


def test_a_failure_while_a_stop_waits_for_its_turn_starts_nothing(run):
    async def body(daemon):
        await daemon.install()
        async with daemon.manager._locks[HELLO]:  # it is starting, for example
            stopping = asyncio.create_task(daemon.manager.stop(HELLO))
            await asyncio.sleep(0)
            await daemon.crash()
        await stopping
        await asyncio.wait(daemon.manager._restarts.values())  # the one of the crash, cancelled
        assert (daemon.state, daemon.manager._running) == ("stopped", {})

    run(body)
