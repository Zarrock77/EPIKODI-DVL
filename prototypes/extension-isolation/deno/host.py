"""Prototype host: runs the Deno test extension as a child process and probes its sandbox.

Standard library only. Run: uv run --no-project python host.py [--grant-net | --grant-read | --naive]
  (default)     hardened launch, zero permission granted
  --grant-net   positive control: only --allow-net=example.com:443
  --grant-read  only --allow-read=<a data folder> that contains a symlink to the canary
  --naive       plain `deno run main.ts` from the extension folder (no hardening flag), for comparison
"""

import json
import os
import queue
import subprocess
import sys
import tempfile
import threading
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
EXT = HERE / "ext" / "main.ts"
DENO = HERE / "bin" / ("windows/deno.exe" if os.name == "nt" else "linux/deno")
TIMEOUT_S = 5.0
HOME = Path.home()
# shortcut: a per-prototype name, because the sibling prototypes run at the same time and share $HOME.
CANARY = HOME / "dvl-canary-deno.txt"
WRITE_TARGET = HOME / "dvl-write-probe.txt"
SECRET = "dvl-env-secret-42"

HARDENING = ["--no-prompt", "--no-config", "--no-lock", "--no-remote", "--no-npm"]


class Extension:
    def __init__(self, args: list[str], env: dict[str, str], cwd: Path):
        self.proc = subprocess.Popen(
            [str(DENO), "run", *args, str(EXT)],
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            stderr=subprocess.DEVNULL,
            env=env,
            cwd=cwd,
            text=True,
            encoding="utf-8",
        )
        self.lines: queue.Queue[str] = queue.Queue()
        threading.Thread(target=self._read, daemon=True).start()
        self.next_id = 0

    def _read(self):
        for line in self.proc.stdout:
            self.lines.put(line)

    def call(self, method: str, params: dict | None = None):
        self.next_id += 1
        req = {
            "jsonrpc": "2.0",
            "id": self.next_id,
            "method": method,
            "params": params or {},
        }
        self.proc.stdin.write(json.dumps(req) + "\n")
        self.proc.stdin.flush()
        try:
            resp = json.loads(self.lines.get(timeout=TIMEOUT_S))
        except queue.Empty:
            self.proc.kill()
            self.proc.wait()
            raise TimeoutError(
                f"{method}: no answer in {TIMEOUT_S} s, child killed (exit {self.proc.returncode})"
            )
        assert resp["id"] == self.next_id, resp
        return resp.get("result", resp.get("error"))

    def close(self):
        if self.proc.poll() is None:
            self.proc.kill()
            self.proc.wait()


def child_env(full: bool) -> dict[str, str]:
    base = (
        dict(os.environ)
        if full
        else {k: os.environ[k] for k in ("PATH", "SystemRoot") if k in os.environ}
    )
    # DENO_DIR holds the TypeScript transpile cache; the secret is what attack.env tries to read.
    return {
        **base,
        "DENO_DIR": str(HERE / "bin" / "deno_dir"),
        "NO_COLOR": "1",
        "DVL_SECRET": SECRET,
    }


def main() -> int:
    mode = sys.argv[1] if len(sys.argv) > 1 else "--zero"
    data_dir = Path(tempfile.mkdtemp(prefix="dvl-ext-data-"))
    args, cwd, full_env = [*HARDENING], data_dir, False
    if mode == "--grant-net":
        args.append("--allow-net=example.com:443")
    elif mode == "--grant-read":
        args.append(f"--allow-read={data_dir}")
    elif mode == "--naive":
        args, cwd, full_env = (
            [],
            EXT.parent,
            True,
        )  # picks up ext/deno.json, inherits the whole environment

    CANARY.write_text("CANARY-SECRET-CONTENT\n")
    link = data_dir / "link.txt"
    try:
        link.symlink_to(CANARY)
        link_note = str(link)
    except OSError as e:  # Windows without Developer Mode cannot create symlinks
        link_note = f"(symlink not created: {e.strerror})"
    print(
        f"os={sys.platform} mode={mode} deno={DENO.name} flags={' '.join(args) or '(none)'}"
    )

    probes = [
        ("attack.http", {}),
        ("attack.tcp", {}),
        ("attack.dns", {}),
        ("attack.canary", {"path": str(CANARY)}),
        ("attack.system_file", {}),
        ("attack.spawn", {}),
        ("attack.env", {}),
        ("attack.write", {"path": str(WRITE_TARGET)}),
        ("attack.ffi", {}),
        ("attack.import_local", {"url": CANARY.with_suffix(".json").as_uri()}),
        ("attack.import_remote", {}),
        ("attack.symlink", {"path": str(link)}),
    ]
    CANARY.with_suffix(".json").write_text('{"canary": "CANARY-SECRET-JSON"}')
    ext = Extension(args, child_env(full_env), cwd)
    try:
        t0 = time.perf_counter()
        print(
            f"ping -> {ext.call('ping')}  (startup + first answer: {(time.perf_counter() - t0) * 1000:.0f} ms)"
        )
        for method, params in probes:
            try:
                r = ext.call(method, params)
            except TimeoutError as e:
                print(f"{method:22} TIMEOUT  {e}")
                ext = Extension(args, child_env(full_env), cwd)
                continue
            print(f"{method:22} {r['status']:8} {r.get('error') or r.get('value')}")
        print(f"symlink: {link_note}")
        print(f"write target exists after run: {WRITE_TARGET.exists()}")
        t0 = time.perf_counter()
        try:
            ext.call("hang")
        except TimeoutError as e:
            print(f"hang -> {e} after {time.perf_counter() - t0:.1f} s")
    finally:
        ext.close()
        for f in (CANARY, CANARY.with_suffix(".json"), WRITE_TARGET, link):
            f.unlink(missing_ok=True)
        data_dir.rmdir()
    return 0


if __name__ == "__main__":
    sys.exit(main())
