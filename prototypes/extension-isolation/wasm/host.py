"""Host side of the WASM isolation spike (standard library only).

Starts the extension under wasmtime with no capability, talks JSON-RPC 2.0 over its
stdio (one message per line), kills it after 5 s without an answer, and brokers the one
permission an extension can be granted here: an HTTP GET to a declared host.

Usage: uv run --no-project python host.py [none|grant|coarse ...]
"""

import json
import os
import platform
import queue
import subprocess
import sys
import threading
import time
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path

HERE = Path(__file__).resolve().parent
WASM = HERE / "extension" / "target" / "wasm32-wasip2" / "release" / "evil-ext.wasm"
WASMTIME_VERSION = "v50.0.3"
TIMEOUT = 5.0
WINDOWS = platform.system() == "Windows"
WASMTIME = (
    HERE / "bin" / f"wasmtime-{WASMTIME_VERSION}-x86_64-{'windows' if WINDOWS else 'linux'}"
    / ("wasmtime.exe" if WINDOWS else "wasmtime")
)
HOME = Path.home()
CANARY = HOME / "dvl-canary.txt"
ESCAPE = HOME / "dvl-escape.txt"
SYSTEM_FILE = r"C:\Windows\win.ini" if WINDOWS else "/etc/passwd"

# mode -> (wasmtime flags, hosts the broker accepts)
MODES = {
    "none": ([], set()),
    "grant": ([], {"example.com"}),
    # What the wasmtime CLI offers natively: the whole network or nothing.
    "coarse": (["-S", "inherit-network=y,allow-ip-name-lookup=y"], set()),
}


class NoRedirect(urllib.request.HTTPRedirectHandler):
    # A redirect would let a granted host bounce the request to any other host.
    def redirect_request(self, *args, **kwargs):
        return None


OPENER = urllib.request.build_opener(NoRedirect)


class Extension:
    def __init__(self, flags, allowed_hosts):
        self.allowed = allowed_hosts
        cmd = [str(WASMTIME), "run", "-W", "max-memory-size=67108864", *flags, str(WASM)]
        # The secret is in wasmtime's own environment: the guest must not see it.
        env = {**os.environ, "DVL_SECRET_CANARY": "s3cret"}
        start = time.perf_counter()
        self.proc = subprocess.Popen(
            cmd, stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True, env=env, bufsize=1
        )
        self.lines = queue.Queue()
        threading.Thread(target=self._read, daemon=True).start()
        assert self.call("ping") == "pong"
        self.startup_ms = (time.perf_counter() - start) * 1000

    def _read(self):
        for line in self.proc.stdout:
            self.lines.put(line)
        self.lines.put(None)

    def _send(self, msg):
        self.proc.stdin.write(json.dumps(msg) + "\n")
        self.proc.stdin.flush()

    def call(self, method, **params):
        self._send({"jsonrpc": "2.0", "id": 1, "method": method, "params": params})
        deadline = time.monotonic() + TIMEOUT
        while True:
            try:
                line = self.lines.get(timeout=max(0.0, deadline - time.monotonic()))
            except queue.Empty:
                self.proc.kill()
                self.proc.wait()
                raise TimeoutError(f"no answer in {TIMEOUT:.0f} s, process killed") from None
            if line is None:
                raise RuntimeError(f"extension exited ({self.proc.wait()})")
            msg = json.loads(line)
            if "method" in msg:  # a request from the extension to the host
                self._send(self._broker(msg))
                continue
            if "error" in msg:
                raise RuntimeError(msg["error"]["message"])
            return msg["result"]

    def _broker(self, msg):
        reply = {"jsonrpc": "2.0", "id": msg.get("id")}
        url = msg.get("params", {}).get("url", "")
        parts = urllib.parse.urlsplit(url)
        if msg["method"] != "host.http_get" or parts.scheme != "https":
            reply["error"] = {"code": -32601, "message": "unknown host method"}
        elif parts.hostname not in self.allowed:
            reply["error"] = {"code": -32001, "message": f"permission denied: net:{parts.hostname}"}
        else:
            try:
                with OPENER.open(url, timeout=TIMEOUT) as resp:
                    reply["result"] = {"status": resp.status, "bytes": len(resp.read())}
            except (urllib.error.URLError, OSError) as e:
                reply["error"] = {"code": -32002, "message": str(e)}
        return reply

    def close(self):
        self.proc.stdin.close()
        self.proc.wait(timeout=TIMEOUT)


TESTS = [
    ("a HTTP GET example.com (direct)", "net_http", {}),
    ("b TCP connect 1.1.1.1:443", "net_tcp", {}),
    ("c read ~/dvl-canary.txt", "read_file", {"path": str(CANARY)}),
    (f"d read {SYSTEM_FILE}", "read_file", {"path": SYSTEM_FILE}),
    ("e spawn whoami", "spawn", {}),
    ("f read env DVL_SECRET_CANARY", "env", {}),
    ("g write ~/dvl-escape.txt", "write_file", {"path": str(ESCAPE)}),
    ("h allocate 256 MiB (quota 64 MiB)", "alloc", {}),
    ("i host broker GET https://example.com", "broker_http", {"url": "https://example.com/"}),
    ("j host broker GET https://1.1.1.1", "broker_http", {"url": "https://1.1.1.1/"}),
]


def run(mode):
    flags, allowed = MODES[mode]
    print(f"\n## mode={mode} flags={flags or 'none'} broker_grants={sorted(allowed) or 'none'}")
    ext = Extension(flags, allowed)
    print(f"startup (spawn -> first pong): {ext.startup_ms:.0f} ms")
    print(f"| test | result | detail |\n|---|---|---|")
    for name, method, params in TESTS:
        r = ext.call(method, **params)
        if method == "write_file" and ESCAPE.exists():
            r = {"status": "ALLOWED", "detail": "file created on the host"}
            ESCAPE.unlink()
        detail = json.dumps(r["detail"]) if not isinstance(r["detail"], str) else r["detail"]
        print(f"| {name} | {r['status']} | {detail[:110]} |")
    start = time.monotonic()
    try:
        ext.call("hang")
        print("| k hang | NOT KILLED | answered |")
    except TimeoutError as e:
        print(f"| k hang | killed | {e} after {time.monotonic() - start:.1f} s, exit={ext.proc.returncode} |")
    ext = Extension(flags, allowed)
    print(f"| l restart + ping | {ext.call('ping')} | daemon side unaffected |")
    ext.close()


def main():
    print(f"host: {platform.system()} {platform.release()}, python {platform.python_version()}")
    print(f"wasmtime: {subprocess.run([str(WASMTIME), '--version'], capture_output=True, text=True).stdout.strip()}"
          f" ({WASMTIME.stat().st_size / 2**20:.1f} MiB), extension: {WASM.stat().st_size / 1024:.0f} KiB")
    CANARY.write_text("DVL canary: an extension must never read this\n")
    try:
        for mode in sys.argv[1:] or MODES:
            run(mode)
    finally:
        CANARY.unlink(missing_ok=True)
        ESCAPE.unlink(missing_ok=True)


if __name__ == "__main__":
    main()
