"""How an extension process is launched: the pinned Deno binary and its flags (ADR 0006, sections 1 and 2).

`launch_command` is a pure function: from the granted permissions it builds the only flags Deno gets,
and an environment that holds nothing of the daemon's. docs/daemon/extension-runtime.md explains each
flag; tests/test_extension_runtime.py checks them. `info_command` and `outside_modules` check, before
each start, that the code imports no file outside the extension: Deno does not ask for the read
permission to load a module. `prepare_deno_dir` keeps `localStorage` and the Cache API behind `storage`.
"""

import os
import sys
from pathlib import Path
from urllib.parse import urlparse
from urllib.request import url2pathname

from .manifest import NETWORK

DENO_NAME = "deno.exe" if sys.platform == "win32" else "deno"
# Always on, permission or not (ADR 0006, section 2, finding 3 to 5).
HARDENING = ("--no-prompt", "--no-config", "--no-lock", "--no-remote", "--no-npm")
# Checked against the resolved address, so a granted name can never reach this machine, the local
# network or a multicast group. Deno 2.9.8 takes no IPv6 range here, only single addresses; `[::]`
# reaches the loopback on Linux.
DENY_NET = (
    "127.0.0.0/8,10.0.0.0/8,172.16.0.0/12,192.168.0.0/16,169.254.0.0/16,100.64.0.0/10,0.0.0.0/8,"
    "224.0.0.0/4,198.18.0.0/15,[::1],[::]"
)
HEAP_MB = 128  # ADR 0006, section 6; the memory of the whole process is in limits.py
_KEPT_ENV = ("PATH", "SystemRoot")  # SystemRoot: Windows libraries need it to load
# In DENO_DIR: where Deno 2.9.8 writes `localStorage` and the Cache API, without asking for a permission.
WEB_STORAGE = "location_data"


def find_deno(configured: Path | None) -> Path | None:
    """The Deno binary: `MEDIAD_DENO` when set, else next to the executable, else daemon/bin in development."""
    if configured is not None:
        return configured if configured.is_file() else None
    candidates = [Path(__file__).resolve().parents[2] / "bin" / DENO_NAME]  # scripts/install_deno.py
    if getattr(sys, "frozen", False):  # the PyInstaller executable: the packages put Deno next to it
        candidates.insert(0, Path(sys.executable).parent / DENO_NAME)
    return next((c for c in candidates if c.is_file()), None)


def launch_command(deno: Path, entry: Path, deno_dir: Path, permissions: list[str]) -> tuple[list[str], dict[str, str]]:
    """The argv and the environment of an extension; run it with its data folder as working folder.

    Each granted permission adds its flag; nothing else is ever allowed: no `-A`, `-P`, `--allow-run`,
    `--allow-ffi`, `--allow-sys`, `--allow-env`, and reading or writing only the extension's data folder.
    That folder is given as `.`: Deno splits a flag value on commas, so a path holding one ("Doe, John")
    would grant its pieces.
    """
    hosts = [p.removeprefix(NETWORK) for p in permissions if p.startswith(NETWORK)]
    allow = [f"--allow-net={','.join(f'{h}:443' for h in hosts)}"] if hosts else []
    if "storage" in permissions:
        allow += ["--allow-read=.", "--allow-write=."]
    argv = [
        str(deno),
        "run",
        *HARDENING,
        f"--deny-net={DENY_NET}",
        f"--v8-flags=--max-old-space-size={HEAP_MB}",
        *allow,
        str(entry),
    ]
    return argv, _environment(deno_dir)


def prepare_deno_dir(deno_dir: Path, permissions: list[str]) -> None:
    """Create the DENO_DIR of an extension; OSError when its web storage cannot be closed.

    Deno has no flag to refuse `localStorage` and `caches`. Without `storage`, an empty file takes the
    place of the folder they write to, so both throw and nothing is kept. A folder already there is an
    OSError: the extension must not start with what it holds.
    """
    deno_dir.mkdir(parents=True, exist_ok=True)
    if "storage" not in permissions:
        (deno_dir / WEB_STORAGE).write_bytes(b"")


def info_command(deno: Path, entry: Path, deno_dir: Path) -> tuple[list[str], dict[str, str]]:
    """The argv and the environment of `deno info --json`: the module graph of `entry`, with the same
    hardening flags as a run (no remote, npm or config file). The entry is given as a file URL: `deno
    info` reads an absolute Windows path as a URL of scheme `c:`, and would then list no import at all."""
    argv = [str(deno), "info", "--json", "--no-config", "--no-lock", "--no-remote", "--no-npm", entry.as_uri()]
    return argv, _environment(deno_dir)


def outside_modules(graph: dict, folder: Path, entry: Path) -> list[str] | None:
    """The local modules of a `deno info --json` graph that are not files of `folder`, as paths; None
    when the graph does not hold `entry` as a module Deno parsed, so that its imports are unknown.

    A static `import` (JSON, JavaScript or TypeScript), and a dynamic one with a literal specifier,
    loads its file without the read permission: such a file must be one of the extension.
    """
    modules = [m for m in graph.get("modules", []) if isinstance(m, dict)]
    if not any(m.get("kind") == "esm" and _local_path(m.get("specifier")) == entry.resolve() for m in modules):
        return None
    redirects = graph.get("redirects", {})
    specifiers = _specifiers(graph) | set(graph.get("roots", [])) | set(redirects) | set(redirects.values())
    root, outside = folder.resolve(), []
    for specifier in sorted(specifiers):
        url = urlparse(specifier)
        if url.scheme != "file":
            continue  # remote and npm ones are refused by the run flags, node: ones by the permissions
        path = _local_path(specifier)
        if path is None or not path.is_relative_to(root):
            outside.append(url2pathname(url.path))
    return outside


def _local_path(specifier) -> Path | None:
    """The resolved path of a `file:` URL of this machine; None for anything else (a network share too)."""
    url = urlparse(specifier) if isinstance(specifier, str) else None
    if url is None or url.scheme != "file" or url.netloc:
        return None
    return Path(url2pathname(url.path)).resolve()


def _specifiers(node) -> set[str]:
    """Every `specifier` value of the graph: the modules and their dependencies."""
    if isinstance(node, list):
        return set().union(*map(_specifiers, node))
    if not isinstance(node, dict):
        return set()
    found = {v for k, v in node.items() if k == "specifier" and isinstance(v, str)}
    return found.union(*map(_specifiers, node.values()))


def _environment(deno_dir: Path) -> dict[str, str]:
    env = {k: os.environ[k] for k in _KEPT_ENV if k in os.environ}
    # Without the node shim, Deno would put a 98 MB copy of itself (`node.exe`) in each DENO_DIR.
    return env | {"DENO_DIR": str(deno_dir), "DENO_DISABLE_NODE_SHIM": "1", "NO_COLOR": "1"}
