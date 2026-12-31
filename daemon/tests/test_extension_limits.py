"""The memory and CPU limits of an extension process (#473): the rule with fake measures and a fake clock, then
the measures on a real process. test_extension_faulty.py runs the limits on real extensions."""

import asyncio
import os
import subprocess
import sys
from pathlib import Path
from types import SimpleNamespace

import pytest

from mediad.extensions import limits, rpc
from mediad.extensions.limits import INTERVAL, MB, Usage, usage, watch
from mediad.extensions.rpc import Channel, ExtensionFailed

FAKE = Path(__file__).with_name("fake_extension.py")


def _watch(steps) -> tuple[list, int]:
    """What `watch` reports for a process that uses, at each measure, `(MB of memory, share of a core since
    the last one)`; and the number of measures. None: the process is gone."""
    process = SimpleNamespace(pid=1, returncode=None)
    failures, now, cpu, measures = [], [0.0], [0.0], iter(steps)
    count = 0

    def measure(pid):
        nonlocal count
        count += 1
        step = next(measures)
        if step is None:
            return None
        cpu[0] += step[1] * INTERVAL
        return Usage(step[0] * MB, cpu[0])

    async def sleep(seconds):
        now[0] += seconds
        if count == len(steps):
            process.returncode = 0  # it ended between two measures

    async def fail(reason, detail):
        failures.append((reason, detail))

    asyncio.run(watch(process, fail, measure, lambda: now[0], sleep))
    return failures, count


def test_a_normal_extension_is_never_stopped():
    assert _watch([(60, 0.02)] * 100) == ([], 100)


def test_the_memory_limit_is_checked_at_each_measure():
    assert _watch([(100, 0), (256, 0), (256, 0)]) == ([], 3)
    assert _watch([(100, 0), (300, 0), (300, 0)]) == (
        [("too_much_memory", "it uses 300 MB, the limit is 256 MB")],
        2,
    )


def test_the_cpu_limit_is_an_average_over_30_seconds():
    assert _watch([(60, 0.5)] * 100) == ([], 100)
    failures, count = _watch([(60, 1.0)] * 100)
    assert failures == [("too_much_cpu", "it used 100% of a core over 30 s, the limit is 50%")]
    assert (count - 1) * INTERVAL == 30


def test_a_short_peak_of_cpu_is_accepted_and_a_long_one_after_a_quiet_time_is_not():
    quiet, busy = [(60, 0.0)] * 50, (60, 1.0)
    assert _watch([*quiet, *[busy] * 7, *quiet]) == ([], 107)  # 14 s
    failures, _ = _watch([*quiet, *[busy] * 20, *quiet])  # the quiet time before is forgotten
    assert [reason for reason, _ in failures] == ["too_much_cpu"]


def test_a_process_that_ends_between_two_measures_is_not_a_failure():
    assert _watch([(60, 0.1), None]) == ([], 2)
    assert _watch([(60, 0.1)]) == ([], 1)


def test_a_measure_that_breaks_is_told_in_the_log(caplog):
    def measure(pid):
        raise ValueError("a /proc file that cannot be read")

    async def fail(reason, detail):
        raise AssertionError(reason)

    asyncio.run(watch(SimpleNamespace(pid=7, returncode=None), fail, measure))
    assert "process 7: its memory and CPU are no longer measured" in caplog.text


@pytest.mark.skipif(sys.platform == "win32", reason="the measures of /proc")
def test_a_kernel_without_swap_is_measured(monkeypatch):
    files = {
        "/proc/7/status": "Name:\tdeno\nVmRSS:\t    2048 kB\n",  # and no VmSwap line
        "/proc/7/stat": "7 (de no) S 1 1 1 0 0 0 0 0 0 0 300 200 0 0",
    }
    monkeypatch.setattr(limits, "Path", lambda path: SimpleNamespace(read_text=lambda: files[path]))
    assert usage(7) == Usage(2048 * 1024, 500 / os.sysconf("SC_CLK_TCK"))


def test_the_measures_of_a_real_process():
    code = """
import sys, time
kept = bytearray(b"x" * (100 << 20))
print(flush=True)
end = time.process_time() + 0.5
while time.process_time() < end:
    pass
print(flush=True)
sys.stdin.read()
"""
    python = getattr(sys, "_base_executable", sys.executable)  # Windows: the one of a venv only starts another process
    with subprocess.Popen([python, "-c", code], stdin=subprocess.PIPE, stdout=subprocess.PIPE) as process:
        process.stdout.readline()
        before = usage(process.pid)
        process.stdout.readline()
        after = usage(process.pid)
        process.stdin.close()
        process.wait()
        assert usage(process.pid) is None  # although Python still holds it, on Windows
        assert 100 * MB < before.memory < 200 * MB
        assert 0.4 < after.cpu - before.cpu < 1.5
    assert usage(999_999_999) is None


def test_a_full_javascript_memory_is_told_apart_from_a_crash():
    async def main():
        process = await asyncio.create_subprocess_exec(
            sys.executable, str(FAKE), stdin=-1, stdout=-1, stderr=-1, limit=rpc.MAX_LINE + 2
        )
        failures = []
        channel = Channel(process, "org.dvl.fake", [], {}, lambda *why: failures.append(why))
        await channel.call("stderr", {"text": "# Fatal JavaScript out of memory: Ineffective mark-compacts"})
        with pytest.raises(ExtensionFailed):
            await channel.call("exit")
        await channel.close()
        return failures

    assert asyncio.run(main()) == [("too_much_memory", "its JavaScript memory is full (the limit is 128 MB)")]
