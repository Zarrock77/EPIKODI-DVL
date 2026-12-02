"""JSON-RPC 2.0 between the daemon and one extension process (ADR 0006, section 3).

One JSON object per line on the child's stdin and stdout, in both directions. The daemon calls the
extension (`initialize`, `shutdown`...) with `Channel.call`; the extension calls the daemon, and every
such call is checked against the extension's permissions before its method runs. The protocol and its
bounds are explained in docs/daemon/extension-runtime.md.

Versioning: `PROTOCOL_VERSION` is sent in `initialize`. Adding a method or an optional field keeps it;
removing or changing one is a new version, which the manifest's `api_version` must ask for.
"""

import asyncio
import contextlib
import json
import logging
import time
from collections import deque
from collections.abc import Callable
from dataclasses import dataclass
from typing import Any

log = logging.getLogger("mediad.extensions")

PROTOCOL_VERSION = "1"
MAX_LINE = 1024 * 1024  # bytes of one message; a longer line kills the process
CALL_TIMEOUT = 5.0  # seconds a call of the daemon waits for its answer; then the process is killed
RATE = 20  # calls per second an extension may make; the next ones are refused
STDERR_LINE = 500  # characters of one stderr line kept in the daemon log

PARSE_ERROR, INVALID_REQUEST, METHOD_NOT_FOUND, INTERNAL_ERROR = -32700, -32600, -32601, -32603
PERMISSION_DENIED, RATE_LIMITED = -32001, -32002


@dataclass(frozen=True)
class Method:
    """A method the daemon offers to extensions: the permission it needs (None: any extension) and its code."""

    permission: str | None
    run: Callable[[dict], Any]


class RpcError(Exception):
    """An error answer of the extension to a call of the daemon."""

    def __init__(self, code: int, message: str) -> None:
        super().__init__(f"{code}: {message}")
        self.code = code


class ExtensionFailed(Exception):
    """The process broke the protocol, did not answer in time or exited: it is killed, the call is lost."""


class Channel:
    """The protocol over the pipes of `process`; `on_failure` is told once why it broke, unless it was closed."""

    def __init__(
        self,
        process: asyncio.subprocess.Process,
        extension_id: str,
        permissions: list[str],
        methods: dict[str, Method],
        on_failure: Callable[[str], None] = lambda reason: None,
        clock: Callable[[], float] = time.monotonic,
    ) -> None:
        self.process, self.extension_id = process, extension_id
        self._permissions, self._methods, self._on_failure, self._clock = set(permissions), methods, on_failure, clock
        self._pending: dict[int, asyncio.Future] = {}
        self._next_id = 0
        self._calls: deque[float] = deque()  # times of the extension's last calls, for the rate limit
        self._closing = False
        self.failure: str | None = None
        self._tasks = [asyncio.create_task(self._read_stdout()), asyncio.create_task(self._read_stderr())]

    async def call(self, method: str, params: dict | None = None, timeout: float | None = None) -> Any:
        """The result of `method`, RpcError for an error answer, ExtensionFailed when the process broke."""
        timeout = CALL_TIMEOUT if timeout is None else timeout
        if self.failure:
            raise ExtensionFailed(self.failure)
        self._next_id += 1
        call_id = self._next_id
        future = asyncio.get_running_loop().create_future()
        self._pending[call_id] = future
        try:
            await self._send({"jsonrpc": "2.0", "id": call_id, "method": method, "params": params or {}})
            return await asyncio.wait_for(future, timeout)
        except TimeoutError:
            await self.fail(f"no answer to {method} in {timeout:g} s")
            raise ExtensionFailed(self.failure) from None
        finally:
            self._pending.pop(call_id, None)

    async def stop(self, grace: float) -> None:
        """`shutdown`, then kill after `grace` seconds if the process is still there; `on_failure` is not called."""
        self._closing = True  # the exit that follows is expected, not a failure
        with contextlib.suppress(ExtensionFailed, RpcError, TimeoutError):
            await self.call("shutdown", timeout=grace)
            await asyncio.wait_for(self.process.wait(), grace)
        await self.close()

    async def close(self) -> None:
        """Kill the process if it still runs and stop reading it; `on_failure` is not called."""
        self._closing = True
        await self._kill()
        for task in self._tasks:
            task.cancel()
        await asyncio.gather(*self._tasks, return_exceptions=True)
        self._reject(ExtensionFailed("the extension was stopped"))

    async def fail(self, reason: str) -> None:
        """Kill the process for `reason` (logged, given to `on_failure` once)."""
        if self.failure or self._closing:
            return
        self.failure = reason
        log.warning("extension %s stopped: %s", self.extension_id, reason)
        await self._kill()
        self._reject(ExtensionFailed(reason))
        self._on_failure(reason)

    async def _kill(self) -> None:
        if self.process.returncode is None:
            with contextlib.suppress(ProcessLookupError):
                self.process.kill()
        await self.process.wait()

    def _reject(self, error: Exception) -> None:
        for future in self._pending.values():
            if not future.done():
                future.set_exception(error)

    async def _send(self, message: dict) -> None:
        try:
            self.process.stdin.write(json.dumps(message, ensure_ascii=False).encode() + b"\n")
            await self.process.stdin.drain()
        except (ConnectionError, RuntimeError) as exc:  # the process is gone
            await self.fail(f"its input is closed ({type(exc).__name__})")
            raise ExtensionFailed(self.failure) from None

    async def _read_stdout(self) -> None:
        while True:
            try:
                line = await self.process.stdout.readline()
            except (ValueError, asyncio.LimitOverrunError):  # no line break within the limit
                await self.fail(f"a message is longer than {MAX_LINE} bytes")
                return
            if not line:
                await self.process.wait()
                await self.fail(f"it exited with code {self.process.returncode}")
                return
            if len(line) > MAX_LINE:
                await self.fail(f"a message is longer than {MAX_LINE} bytes")
                return
            if not line.strip():
                continue
            try:
                message = json.loads(line)
            except ValueError:
                # stdout carries the protocol only (logs go to stderr): anything else is a broken extension.
                await self.fail("its output is not JSON (write logs to stderr)")
                return
            await self._receive(message)

    async def _receive(self, message: Any) -> None:
        if isinstance(message, dict) and isinstance(message.get("method"), str):
            answer = self._dispatch(message)
            if "id" in message and answer is not None:
                await self._send({"jsonrpc": "2.0", "id": message["id"], **answer})
        elif isinstance(message, dict) and "id" in message and ("result" in message or "error" in message):
            future = self._pending.get(message["id"])
            if future is None or future.done():
                return  # an answer to a call that timed out, or a made-up id: nothing waits for it
            error = message.get("error")
            if error is None:
                future.set_result(message.get("result"))
            else:
                code = error.get("code") if isinstance(error, dict) else None
                text = error.get("message") if isinstance(error, dict) else None
                future.set_exception(RpcError(code if isinstance(code, int) else INTERNAL_ERROR, str(text)[:200]))
        else:
            await self.fail("it sent a message that is neither a call nor an answer")

    def _dispatch(self, message: dict) -> dict | None:
        """The answer to a call of the extension: its permission, the rate limit, then the method."""
        now = self._clock()
        while self._calls and now - self._calls[0] >= 1.0:
            self._calls.popleft()
        if len(self._calls) >= RATE:
            return _error(RATE_LIMITED, f"more than {RATE} calls per second")
        self._calls.append(now)
        method = self._methods.get(message["method"])
        if method is None:
            return _error(METHOD_NOT_FOUND, "method not found")
        if method.permission is not None and method.permission not in self._permissions:
            return _error(PERMISSION_DENIED, "permission denied", {"permission": method.permission})
        params = message.get("params", {})
        if not isinstance(params, dict):
            return _error(INVALID_REQUEST, "params must be an object")
        try:
            return {"result": method.run(params)}
        except Exception:
            log.exception("extension %s: %s failed", self.extension_id, message["method"])
            return _error(INTERNAL_ERROR, "internal error")

    async def _read_stderr(self) -> None:
        """Each line of stderr goes to the daemon log with the extension id, cut and escaped (%r)."""
        buffer = b""
        while chunk := await self.process.stderr.read(64 * 1024):
            buffer += chunk
            *lines, buffer = buffer.split(b"\n")
            buffer = buffer[-MAX_LINE:]  # a line without an end is never kept whole
            for line in lines:
                if line.strip():
                    text = line.removesuffix(b"\r").decode(errors="replace")[:STDERR_LINE]  # Windows ends with \r\n
                    log.info("extension %s: %r", self.extension_id, text)


def _error(code: int, message: str, data: dict | None = None) -> dict:
    return {"error": {"code": code, "message": message, **({"data": data} if data else {})}}
