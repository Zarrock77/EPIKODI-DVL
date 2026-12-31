"""An extension process never outlives the daemon, even one that is killed (ADR 0006 section 6, #474).

A normal stop ends every extension (`manager.shutdown`), and the SDK ends one whose input closes. This is for
the others: the system kills them when the daemon dies, whatever they do.
"""

import ctypes
import logging
import os
import signal
import sys
from functools import cache

from .limits import MAX_MEMORY

log = logging.getLogger("mediad.extensions")

if sys.platform == "win32":
    from ctypes import wintypes

    _kernel32 = ctypes.WinDLL("kernel32", use_last_error=True)
    _kernel32.CreateJobObjectW.restype = wintypes.HANDLE
    _kernel32.CreateJobObjectW.argtypes = (ctypes.c_void_p, wintypes.LPCWSTR)
    _kernel32.SetInformationJobObject.argtypes = (wintypes.HANDLE, ctypes.c_int, ctypes.c_void_p, wintypes.DWORD)
    _kernel32.AssignProcessToJobObject.argtypes = (wintypes.HANDLE, wintypes.HANDLE)
    _kernel32.OpenProcess.restype = wintypes.HANDLE
    _kernel32.OpenProcess.argtypes = (wintypes.DWORD, wintypes.BOOL, wintypes.DWORD)
    _kernel32.CloseHandle.argtypes = (wintypes.HANDLE,)
    _CREATE_NO_WINDOW = 0x08000000
    _PROCESS_TERMINATE, _PROCESS_SET_QUOTA = 0x0001, 0x0100
    _EXTENDED_LIMIT_INFORMATION = 9
    _LIMIT_PROCESS_MEMORY, _LIMIT_KILL_ON_JOB_CLOSE = 0x0100, 0x2000

    class _ExtendedLimits(ctypes.Structure):  # JOBOBJECT_EXTENDED_LIMIT_INFORMATION
        _fields_ = (
            ("times", wintypes.LARGE_INTEGER * 2),
            ("flags", wintypes.DWORD),
            ("working_sets", ctypes.c_size_t * 2),
            ("active_processes", wintypes.DWORD),
            ("affinity", ctypes.c_size_t),
            ("priority_and_scheduling", wintypes.DWORD * 2),
            ("io_counters", ctypes.c_ulonglong * 6),
            ("process_memory", ctypes.c_size_t),
            ("job_memory", ctypes.c_size_t),
            ("peaks", ctypes.c_size_t * 2),
        )

    @cache
    def _job() -> int:
        """The job of every extension process. Its handle stays open as long as the daemon lives and no child
        inherits it: Windows closes it with the daemon, however it dies, and kills the processes of the job."""
        job = _kernel32.CreateJobObjectW(None, None)
        # The memory is a second barrier, behind the measure of limits.py: past it, an allocation fails.
        limits = _ExtendedLimits(flags=_LIMIT_KILL_ON_JOB_CLOSE | _LIMIT_PROCESS_MEMORY, process_memory=2 * MAX_MEMORY)
        if not job or not _kernel32.SetInformationJobObject(
            job, _EXTENDED_LIMIT_INFORMATION, ctypes.byref(limits), ctypes.sizeof(limits)
        ):
            raise ctypes.WinError(ctypes.get_last_error())
        return job

    def spawn_options() -> dict:
        """What to give to `create_subprocess_exec` for an extension; call `tie` right after it."""
        return {"creationflags": _CREATE_NO_WINDOW}

    def tie(pid: int) -> None:
        """End the process `pid`, just started, with the daemon."""
        try:
            job = _job()
            process = _kernel32.OpenProcess(_PROCESS_TERMINATE | _PROCESS_SET_QUOTA, False, pid)
            if not process:
                return  # it ended already
            tied = _kernel32.AssignProcessToJobObject(job, process)
            error = ctypes.WinError(ctypes.get_last_error())
            _kernel32.CloseHandle(process)
            if not tied:
                raise error
        except OSError as exc:  # it still runs under its other limits, and a normal stop still ends it
            log.warning("an extension process (%d) would outlive a killed daemon: %s", pid, exc)

else:
    _PR_SET_PDEATHSIG = 1

    def spawn_options() -> dict:
        """What to give to `create_subprocess_exec` for an extension; call `tie` right after it."""
        daemon = os.getpid()
        # Found here: the child of a fork must do as little as possible, and looking a function up takes
        # the lock of the loader, which another thread of the daemon may hold at the fork.
        prctl = ctypes.CDLL(None).prctl

        def in_the_child() -> None:
            prctl(_PR_SET_PDEATHSIG, signal.SIGKILL)  # kept by the exec of Deno
            if os.getppid() != daemon:  # the daemon died before the line above
                os._exit(1)

        return {"preexec_fn": in_the_child}

    def tie(pid: int) -> None:
        """Nothing to do: the process did it before its code ran."""
