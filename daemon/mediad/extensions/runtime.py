"""How an extension process is launched: the pinned Deno binary and its flags (ADR 0006, sections 1 and 2).

`launch_command` is a pure function: from the granted permissions it builds the only flags Deno gets,
and an environment that holds nothing of the daemon's. docs/daemon/extension-runtime.md explains each
flag; tests/test_extension_runtime.py checks them.
"""

import os
import sys
from pathlib import Path

from .manifest import NETWORK

DENO_NAME = "deno.exe" if sys.platform == "win32" else "deno"
# Always on, permission or not (ADR 0006, section 2, finding 3 to 5).
HARDENING = ("--no-prompt", "--no-config", "--no-lock", "--no-remote", "--no-npm")
# Checked against the resolved address, so a granted name can never reach this machine, the local
# network or a multicast group. Deno 2.9.8 takes no IPv6 range here, only single addresses.
DENY_NET = (
    "127.0.0.0/8,10.0.0.0/8,172.16.0.0/12,192.168.0.0/16,169.254.0.0/16,100.64.0.0/10,0.0.0.0/8,"
    "224.0.0.0/4,198.18.0.0/15,[::1]"
)
HEAP_MB = 128  # ADR 0006, section 6; the other caps are #144
_KEPT_ENV = ("PATH", "SystemRoot")  # SystemRoot: Windows libraries need it to load


def find_deno(configured: Path | None) -> Path | None:
    """The Deno binary: `MEDIAD_DENO` when set, else next to the executable, else daemon/bin in development."""
    if configured is not None:
        return configured if configured.is_file() else None
    candidates = [Path(__file__).resolve().parents[2] / "bin" / DENO_NAME]  # scripts/install_deno.py
    if getattr(sys, "frozen", False):  # the PyInstaller executable: the packages put Deno next to it
        candidates.insert(0, Path(sys.executable).parent / DENO_NAME)
    return next((c for c in candidates if c.is_file()), None)


def launch_command(
    deno: Path, entry: Path, data_dir: Path, deno_dir: Path, permissions: list[str]
) -> tuple[list[str], dict[str, str]]:
    """The argv and the environment of an extension; run it with `data_dir` as its working folder.

    Each granted permission adds its flag; nothing else is ever allowed: no `-A`, `-P`, `--allow-run`,
    `--allow-ffi`, `--allow-sys`, `--allow-env`, and reading or writing only the extension's data folder.
    """
    hosts = [p.removeprefix(NETWORK) for p in permissions if p.startswith(NETWORK)]
    allow = [f"--allow-net={','.join(f'{h}:443' for h in hosts)}"] if hosts else []
    if "storage" in permissions:
        allow += [f"--allow-read={data_dir}", f"--allow-write={data_dir}"]
    argv = [
        str(deno),
        "run",
        *HARDENING,
        f"--deny-net={DENY_NET}",
        f"--v8-flags=--max-old-space-size={HEAP_MB}",
        *allow,
        str(entry),
    ]
    env = {k: os.environ[k] for k in _KEPT_ENV if k in os.environ}
    env |= {"DENO_DIR": str(deno_dir), "NO_COLOR": "1"}
    return argv, env
