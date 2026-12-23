"""Faulty extensions never stop the media center (#476): the whole daemon with real Deno processes, one that
fails (tests/extensions/faulty/) and a healthy one. The policy itself is tested with fakes in
test_extension_failures.py, test_extension_limits.py and test_extension_rpc.py; the limits are shortened here."""

import contextlib
import os
import signal
import subprocess
import sys
import time

import pytest
from authed import LOCAL, LOCAL_HEADERS, authed
from extension_package import pack

from mediad.api import app as app_module
from mediad.api.app import create_app
from mediad.extensions import limits, rpc
from mediad.extensions.limits import usage
from mediad.extensions.manager import ExtensionError, ExtensionManager

GOOD, FAULTY = "org.dvl.test.good", "org.dvl.test.faulty"


def _install(client, path, permissions=()):
    with path.open("rb") as file:
        answer = client.post("/extensions", files={"package": file}, data={"permissions": list(permissions)})
    assert answer.status_code == 201, answer.text


def _until(ready, seconds=20):
    end = time.monotonic() + seconds
    while not (value := ready()):
        assert time.monotonic() < end, "nothing happened in time"
        time.sleep(0.02)
    return value


@pytest.mark.parametrize(
    ("fault", "reason", "detail"),
    [
        ("crash", "crashed", "it exited with code 4"),
        ("hang", "no_answer", "no answer to hang in 2 s"),
        ("loop", "too_much_cpu", "of a core over"),
        # Deno stops by itself at 128 MB of JavaScript memory; on Linux its process may pass 256 MB just before.
        ("fill_heap", "too_much_memory", "the limit is"),
        ("fill_buffers", "too_much_memory", "the limit is 256 MB"),
        ("flood", "invalid_messages", "it sends more than 1000 messages a second"),
    ],
)
def test_a_faulty_extension_never_stops_the_daemon(tmp_path, deno, monkeypatch, fault, reason, detail):
    monkeypatch.setattr(rpc, "CALL_TIMEOUT", 2.0)
    monkeypatch.setattr(limits, "INTERVAL", 0.1)
    if fault == "loop":  # not for the others: filling the memory uses the CPU too
        monkeypatch.setattr(limits, "CPU_WINDOW", 1.5)  # the start of Deno takes less than half of it
    managers = []
    new_manager = lambda *args, **kwargs: managers.append(ExtensionManager(*args, **kwargs)) or managers[0]  # noqa: E731
    monkeypatch.setattr(app_module, "ExtensionManager", new_manager)
    app = create_app(LOCAL, db_path=tmp_path / "data" / "mediad.db", deno=deno)
    with authed(app) as client, client.websocket_connect("/ws/events", headers=LOCAL_HEADERS) as events:
        assert events.receive_json()["type"] == "snapshot"
        _install(client, pack(tmp_path, "good"), ["storage"])
        _install(client, pack(tmp_path, "faulty"))
        manager = managers[0]
        healthy, pids, slowest = manager._running[GOOD].process.pid, [], 0.0

        def failed():
            """The other parts of the daemon answer while it fails; then its failure, once it is known."""
            nonlocal slowest
            started = time.monotonic()
            assert client.get("/health").status_code == 200
            assert client.portal.call(manager.call, GOOD, "echo", {"x": 1}) == {"x": 1}
            slowest = max(slowest, time.monotonic() - started)
            listed = {e["id"]: e for e in client.get("/extensions").json()["items"]}[FAULTY]
            return listed if listed["failure"] and listed["failure"]["at"] != before else None

        before = None
        for attempt in range(3):
            pids.append(_until(lambda: manager._running.get(FAULTY)).process.pid)
            client.portal.start_task_soon(_provoke, manager, fault)
            listed = _until(failed)
            before = listed["failure"]["at"]
            assert listed["failure"]["reason"] == reason and detail in listed["failure"]["detail"]
            assert listed["state"] == ("failed" if attempt == 2 else "running")

        assert slowest < 2.0
        assert manager._running[GOOD].process.pid == healthy  # it was not started again
        assert len(set(pids)) == 3 and [usage(pid) for pid in pids] == [None] * 3
        changes = [events.receive_json() for _ in range(5)]
        assert [(e["extension_id"], e["state"]) for e in changes] == [
            (GOOD, "installed"), (GOOD, "running"), (FAULTY, "installed"), (FAULTY, "running"), (FAULTY, "failed"),
        ]  # fmt: skip
        assert changes[-1]["failure"]["reason"] == reason and detail in changes[-1]["failure"]["detail"]
        assert client.post(f"/extensions/{FAULTY}/start").json()["state"] == "running"  # the user may try again
        last = manager._running[FAULTY].process.pid
    assert usage(healthy) is None and usage(last) is None


async def _provoke(manager, fault):
    with contextlib.suppress(ExtensionError):  # the call is lost with the process
        await manager.call(FAULTY, fault)


# The daemon as its own process, with the faulty extension running; it prints its pid and the extension's.
DAEMON = """
import asyncio, os, sys
from pathlib import Path
from mediad.db import open_database
from mediad.extensions.manager import METHODS, ExtensionManager

async def main():
    package, deno = map(Path, sys.argv[1:])
    data = package.parent / "data"
    manager = ExtensionManager(open_database(data / "mediad.db"), data, deno, lambda *_, **__: None, METHODS)
    extension = (await manager.install(package, []))["id"]
    await manager.call(extension, "deaf")
    print(os.getpid(), manager._running[extension].process.pid, flush=True)
    await asyncio.sleep(60)

asyncio.run(main())
"""


def test_a_killed_daemon_leaves_no_deno_process(tmp_path, deno):
    command = [sys.executable, "-c", DAEMON, str(pack(tmp_path, "faulty")), str(deno)]
    with subprocess.Popen(command, stdout=subprocess.PIPE) as process:
        daemon, extension = map(int, process.stdout.readline().split())
        assert usage(extension) is not None
        os.kill(daemon, getattr(signal, "SIGKILL", signal.SIGTERM))  # Windows: TerminateProcess, whatever the signal
        _until(lambda: usage(extension) is None, 5)
