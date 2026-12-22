"""The memory and the CPU an extension process may use (ADR 0006 section 6, #473).

The daemon measures each process every INTERVAL seconds, in the same way on Windows and Linux, and fails
the ones above a limit. docs/daemon/extension-runtime.md gives the measures of a normal extension.
"""

import asyncio
import ctypes
import logging
import os
import sys
import time
from collections import deque
from collections.abc import Awaitable, Callable
from dataclasses import dataclass
from pathlib import Path

MB = 1024 * 1024
MAX_MEMORY = 256 * MB
MAX_CPU = 0.5  # of one core, on average over CPU_WINDOW seconds
CPU_WINDOW = 30.0
INTERVAL = 2.0
log = logging.getLogger("mediad.extensions")


@dataclass(frozen=True)
class Usage:
    memory: int  # bytes, what the system moved to the disk included
    cpu: float  # seconds of one core since the process started


async def watch(
    process: asyncio.subprocess.Process,
    fail: Callable[[str, str], Awaitable[None]],
    measure: Callable[[int], Usage | None] | None = None,
    clock: Callable[[], float] = time.monotonic,
    sleep: Callable[[float], Awaitable[None]] = asyncio.sleep,
) -> None:
    """Measure `process` until it ends; `fail(reason, detail)` once it is above a limit."""
    measure = measure or usage
    samples: deque[tuple[float, float]] = deque()  # (time, cpu)
    try:
        while process.returncode is None and (used := measure(process.pid)) is not None:
            if used.memory > MAX_MEMORY:
                await fail("too_much_memory", f"it uses {used.memory // MB} MB, the limit is {MAX_MEMORY // MB} MB")
                return
            now = clock()
            samples.append((now, used.cpu))
            while len(samples) > 1 and now - samples[1][0] >= CPU_WINDOW:  # keep the last one that is old enough
                samples.popleft()
            then, before = samples[0]
            if now - then >= CPU_WINDOW and (share := (used.cpu - before) / (now - then)) > MAX_CPU:
                detail = f"it used {share:.0%} of a core over {now - then:.0f} s, the limit is {MAX_CPU:.0%}"
                await fail("too_much_cpu", detail)
                return
            await sleep(INTERVAL)
    except Exception:  # the extension runs on without its limits: it must at least be told
        log.exception("process %d: its memory and CPU are no longer measured", process.pid)


if sys.platform == "win32":
    from ctypes import wintypes

    _kernel32 = ctypes.WinDLL("kernel32")
    _kernel32.OpenProcess.restype = wintypes.HANDLE
    _kernel32.OpenProcess.argtypes = (wintypes.DWORD, wintypes.BOOL, wintypes.DWORD)
    _kernel32.CloseHandle.argtypes = (wintypes.HANDLE,)
    _kernel32.GetProcessTimes.argtypes = (wintypes.HANDLE, *[ctypes.POINTER(wintypes.FILETIME)] * 4)
    _kernel32.K32GetProcessMemoryInfo.argtypes = (wintypes.HANDLE, ctypes.c_void_p, wintypes.DWORD)
    _kernel32.GetExitCodeProcess.argtypes = (wintypes.HANDLE, ctypes.POINTER(wintypes.DWORD))
    _PROCESS_QUERY_LIMITED_INFORMATION = 0x1000
    _STILL_ACTIVE = 259

    class _MemoryCounters(ctypes.Structure):  # PROCESS_MEMORY_COUNTERS_EX
        _fields_ = (
            ("size", wintypes.DWORD),
            ("page_faults", wintypes.DWORD),
            ("peak_working_set", ctypes.c_size_t),
            ("working_set", ctypes.c_size_t),
            ("pools", ctypes.c_size_t * 4),
            ("pagefile", ctypes.c_size_t),
            ("peak_pagefile", ctypes.c_size_t),
            ("private", ctypes.c_size_t),
        )

    def usage(pid: int) -> Usage | None:
        """What the process uses now; None once it ended."""
        process = _kernel32.OpenProcess(_PROCESS_QUERY_LIMITED_INFORMATION, False, pid)
        if not process:
            return None
        try:
            memory = _MemoryCounters(size=ctypes.sizeof(_MemoryCounters))
            created, ended, kernel, user = (wintypes.FILETIME() for _ in range(4))
            code = wintypes.DWORD()
            # A process that ended can still be opened, as long as somebody holds it.
            if not _kernel32.GetExitCodeProcess(process, ctypes.byref(code)) or code.value != _STILL_ACTIVE:
                return None
            if not _kernel32.K32GetProcessMemoryInfo(process, ctypes.byref(memory), memory.size):
                return None
            if not _kernel32.GetProcessTimes(process, *map(ctypes.byref, (created, ended, kernel, user))):
                return None
        finally:
            _kernel32.CloseHandle(process)
        cpu = sum((spent.dwHighDateTime << 32) + spent.dwLowDateTime for spent in (kernel, user)) / 1e7  # of 100 ns
        # The private bytes too: Windows takes the pages of an idle process out of its working set.
        return Usage(max(memory.working_set, memory.private), cpu)

else:

    def usage(pid: int) -> Usage | None:
        """What the process uses now; None once it ended."""
        try:
            status = Path(f"/proc/{pid}/status").read_text()
            stat = Path(f"/proc/{pid}/stat").read_text()
        except (FileNotFoundError, ProcessLookupError):
            return None
        sizes = dict(line.split(":", 1) for line in status.splitlines())
        if "VmRSS" not in sizes:  # it ended, and nobody has read its exit code yet
            return None
        # No VmSwap on a kernel built without swap.
        memory = sum(int(sizes.get(name, "0").split()[0]) * 1024 for name in ("VmRSS", "VmSwap"))
        user, system = stat.rpartition(")")[2].split()[11:13]  # the name before « ) » may hold spaces
        return Usage(memory, (int(user) + int(system)) / os.sysconf("SC_CLK_TCK"))
