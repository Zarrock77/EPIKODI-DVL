"""No extension process outlives the daemon, even one that is killed (#474). A normal stop is in
test_extension_lifecycle.py."""

import os
import signal
import subprocess
import sys
import time

from mediad.extensions.limits import usage

# A daemon with one extension that never reads its input, so the end of the pipe does not stop it.
DAEMON = """
import asyncio, os, sys
from mediad.extensions import orphans

async def main():
    python = getattr(sys, "_base_executable", sys.executable)  # Windows: the one of a venv starts another process
    code = "import time; print('ready', flush=True); time.sleep(60)"
    child = await asyncio.create_subprocess_exec(python, "-c", code, stdin=-1, stdout=-1, **orphans.spawn_options())
    orphans.tie(child.pid)
    await child.stdout.readline()
    print(os.getpid(), child.pid, flush=True)
    await asyncio.sleep(60)

asyncio.run(main())
"""


def gone(pid: int, seconds: float = 5) -> bool:
    end = time.monotonic() + seconds
    while usage(pid) is not None and time.monotonic() < end:
        time.sleep(0.05)
    return usage(pid) is None


def test_a_killed_daemon_leaves_no_extension_behind():
    with subprocess.Popen([sys.executable, "-c", DAEMON], stdout=subprocess.PIPE) as process:
        daemon, extension = map(int, process.stdout.readline().split())
        assert usage(extension) is not None
        os.kill(daemon, getattr(signal, "SIGKILL", signal.SIGTERM))  # Windows: TerminateProcess, whatever the signal
        assert gone(extension)
