"""JSON-RPC 2.0 between the daemon and one extension process (ADR 0006, section 3).

One JSON object per line on the child's stdin and stdout, in both directions. The daemon calls the
extension (`initialize`, `shutdown`...) with `Channel.call` and tells it things that expect no answer
with `Channel.notify`; the extension calls the daemon, and every such call is checked against the
extension's permissions before its method runs. The protocol and its bounds are explained in
docs/daemon/extension-runtime.md.

Versioning: `PROTOCOL_VERSION` is sent in `initialize`. Adding a method or an optional field keeps it;
removing or changing one is a new version, which the manifest's `api_version` must ask for.
"""

import asyncio
import contextlib
import inspect
import json
import logging
import time
from collections import deque
from collections.abc import Callable
from dataclasses import dataclass
from typing import Any, Literal

from pydantic import BaseModel, ValidationError

from ..playback.player import CommandRefused
from . import limits
from .runtime import HEAP_MB

log = logging.getLogger("mediad.extensions")

PROTOCOL_VERSION = "1"
MAX_LINE = 1024 * 1024  # bytes of one message; a longer line kills the process
CALL_TIMEOUT = 5.0  # seconds a call of the daemon waits for its answer; then the process is killed
SEND_TIMEOUT = 5.0  # seconds a message waits for room in the input of the process; then it is killed
NOTIFY_QUEUE = 32  # notifications waiting to be written; one more and the process is killed
RATE = 20  # calls per second an extension may make; the next ones are refused
# Messages per second an extension may send, the answers the daemon waits for excepted; one more and the
# process is killed. Refusing them one by one would keep the daemon itself busy.
MAX_MESSAGES = 1000
STDERR_LINE = 500  # characters of one stderr line kept in the daemon log
STDERR_RATE = 20  # stderr lines per second kept in the daemon log; the others are counted, then dropped

OUT_OF_MEMORY = b"Fatal JavaScript out of memory"  # what Deno writes to stderr before it stops, its heap full

PARSE_ERROR, INVALID_REQUEST, METHOD_NOT_FOUND, INTERNAL_ERROR = -32700, -32600, -32601, -32603
INVALID_PARAMS = -32602
PERMISSION_DENIED, RATE_LIMITED, STATE_REFUSED = -32001, -32002, -32003

# Why an extension failed, for the clients to say in plain words; a detail goes with it for the developer.
Reason = Literal["cannot_start", "crashed", "no_answer", "invalid_messages", "too_much_memory", "too_much_cpu"]


@dataclass(frozen=True)
class Method:
    """A method the daemon offers to extensions: the permission it needs (None: any extension) and its code.

    `run` gets the parameters, validated by `params` when one is given; it may be `async`. It raises
    `CommandRefused` when the present state does not allow the call.
    """

    permission: str | None
    run: Callable[[Any], Any]
    params: type[BaseModel] | None = None


class RpcError(Exception):
    """An error answer of the extension to a call of the daemon."""

    def __init__(self, code: int, message: str) -> None:
        super().__init__(f"{code}: {message}")
        self.code = code


class ExtensionFailed(Exception):
    """The process broke the protocol, did not answer in time or exited: it is killed, the call is lost."""


class Channel:
    """The protocol over the pipes of `process`, which is held to its `limits`; `on_failure` is told once why it
    broke, unless it was closed."""

    def __init__(
        self,
        process: asyncio.subprocess.Process,
        extension_id: str,
        permissions: list[str],
        methods: dict[str, Method],
        on_failure: Callable[[Reason, str], None] = lambda reason, detail: None,
        clock: Callable[[], float] = time.monotonic,
    ) -> None:
        self.process, self.extension_id = process, extension_id
        self._permissions, self._methods, self._on_failure, self._clock = set(permissions), methods, on_failure, clock
        self._pending: dict[int, asyncio.Future] = {}
        self._next_id = 0
        self._answering: set[asyncio.Task] = set()  # the calls of the extension an async method still handles
        self._calls: deque[float] = deque()  # times of the extension's last calls, for the rate limit
        self._second, self._messages = clock(), 0  # the messages it sent since `_second`, for MAX_MESSAGES
        self._closing = False
        self.failure: str | None = None  # why it broke, and its `Reason`
        self.failure_reason: Reason | None = None
        self._notifications: asyncio.Queue[dict] = asyncio.Queue(NOTIFY_QUEUE)
        self._out_of_memory = False
        self._writer = asyncio.create_task(self._write_notifications())
        self._watcher = asyncio.create_task(limits.watch(process, self.fail))
        self._stderr = asyncio.create_task(self._read_stderr())
        self._tasks = [asyncio.create_task(self._read_stdout()), self._stderr, self._writer, self._watcher]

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
            await self._send({"jsonrpc": "2.0", "id": call_id, "method": method, "params": params or {}}, timeout)
            return await asyncio.wait_for(future, timeout)
        except TimeoutError:
            await self.fail("no_answer", f"no answer to {method} in {timeout:g} s")
            raise ExtensionFailed(self.failure) from None
        finally:
            self._pending.pop(call_id, None)

    def notify(self, method: str, params: dict, permission: str | None = None) -> None:
        """Queue a message without an answer for an extension that holds `permission` (None: any); never waits."""
        if (permission is not None and permission not in self._permissions) or self.failure or self._closing:
            return
        try:
            self._notifications.put_nowait({"jsonrpc": "2.0", "method": method, "params": params})
        except asyncio.QueueFull:
            detail = f"it does not read its input ({NOTIFY_QUEUE} messages waiting)"
            self._tasks.append(asyncio.create_task(self.fail("no_answer", detail)))

    async def stop(self, grace: float) -> None:
        """`shutdown`, then kill after `grace` seconds in all if the process is still there, whatever it does
        (an extension that reads nothing cannot hold the stop); `on_failure` is not called."""
        self._closing = True  # the exit that follows is expected, not a failure
        with contextlib.suppress(ExtensionFailed, RpcError, TimeoutError):
            async with asyncio.timeout(grace):
                await self.call("shutdown", timeout=grace)
                await self.process.wait()
        await self.close()

    async def close(self) -> None:
        """Kill the process if it still runs and stop reading it; `on_failure` is not called."""
        self._closing = True
        await self._kill()
        stdin = self.process.stdin.transport
        # Linux closes the pipe of an exited process by itself, and aborting it again raises.
        if not stdin.is_closing():
            stdin.abort()  # what it never read is dropped, not kept until the pipe drains
        for task in self._tasks:
            task.cancel()
        await asyncio.gather(*self._tasks, *self._cancel_answering(), return_exceptions=True)
        self._reject(ExtensionFailed("the extension was stopped"))

    async def fail(self, reason: Reason, detail: str) -> None:
        """Kill the process for `reason`; both are logged, and given to `on_failure` once."""
        if self.failure or self._closing:
            return
        self.failure, self.failure_reason = detail, reason
        log.warning("extension %s stopped: %s", self.extension_id, detail)
        await self._kill()
        self._reject(ExtensionFailed(detail))
        self._cancel_answering()
        for task in (self._writer, self._watcher):  # they would wait, on a queue and for the next measure
            if task is not asyncio.current_task():
                task.cancel()
        self._on_failure(reason, detail)

    def _cancel_answering(self) -> list[asyncio.Task]:
        # Not the current one: it may be the task that found the process broken while answering.
        tasks = [task for task in self._answering if task is not asyncio.current_task()]
        for task in tasks:
            task.cancel()
        return tasks

    async def _kill(self) -> None:
        if self.process.returncode is None:
            with contextlib.suppress(ProcessLookupError):
                self.process.kill()
        # What the killed process wrote is dropped. Some Python versions (3.14.4 for one) make wait()
        # also wait for the end of its output pipes, and a pipe paused because nobody reads its full
        # buffer (an extension flooding while the daemon waits to answer it) would never end.
        # asyncio gives no public access to these pipes: `_transport` is the process's own transport.
        for fd in (1, 2):
            pipe = self.process._transport.get_pipe_transport(fd)
            if pipe is not None:
                pipe.close()
        await self.process.wait()

    def _reject(self, error: Exception) -> None:
        for future in self._pending.values():
            if not future.done():
                future.set_exception(error)

    async def _send(self, message: dict, timeout: float | None = None) -> None:
        """Write one message; a process that stops reading its input is killed after `timeout` seconds."""
        timeout = SEND_TIMEOUT if timeout is None else timeout
        try:
            # ASCII: an id holding a lone surrogate is escaped instead of failing to encode.
            self.process.stdin.write(json.dumps(message).encode() + b"\n")
            await asyncio.wait_for(self.process.stdin.drain(), timeout)
        except TimeoutError:
            await self.fail("no_answer", f"it does not read its input ({timeout:g} s)")
            raise ExtensionFailed(self.failure or "it does not read its input") from None
        except (ConnectionError, RuntimeError) as exc:  # the process is gone
            await self.fail("crashed", f"its input is closed ({type(exc).__name__})")
            raise ExtensionFailed(self.failure or "its input is closed") from None

    async def _write_notifications(self) -> None:
        """Write the queued notifications one by one, in order, until the process stops taking them."""
        with contextlib.suppress(ExtensionFailed):  # `_send` already killed it
            while True:
                await self._send(await self._notifications.get())

    async def _read_stdout(self) -> None:
        """Read the messages until the process exits; any error of the reader kills the process, so an
        extension is never left running with nobody reading it."""
        try:
            await self._read_messages()
        except ExtensionFailed:
            pass  # already failed while answering
        except Exception as exc:
            await self.fail("invalid_messages", f"it sent a message the daemon cannot handle ({type(exc).__name__})")

    async def _read_messages(self) -> None:
        while True:
            try:
                line = await self.process.stdout.readline()
            except (ValueError, asyncio.LimitOverrunError):  # no line break within the limit
                await self.fail("invalid_messages", f"a message is longer than {MAX_LINE} bytes")
                return
            if not line:
                await self.process.wait()
                await asyncio.wait({self._stderr}, timeout=1.0)  # its last words
                if self._out_of_memory:
                    await self.fail("too_much_memory", f"its JavaScript memory is full (the limit is {HEAP_MB} MB)")
                else:
                    await self.fail("crashed", f"it exited with code {self.process.returncode}")
                return
            if len(line) > MAX_LINE:
                await self.fail("invalid_messages", f"a message is longer than {MAX_LINE} bytes")
                return
            await asyncio.sleep(0)  # a flood of buffered lines, even empty ones, never holds the event loop
            if self._clock() - self._second >= 1.0:
                self._second, self._messages = self._clock(), 0
            self._messages += 1
            if self._messages > MAX_MESSAGES:
                await self.fail("invalid_messages", f"it sends more than {MAX_MESSAGES} messages a second")
                return
            if not line.strip():
                continue
            try:
                message = json.loads(line)
            except (ValueError, RecursionError):
                # stdout carries the protocol only (logs go to stderr): anything else is a broken extension.
                await self.fail("invalid_messages", "its output is not JSON (write logs to stderr)")
                return
            await self._receive(message)

    async def _receive(self, message: Any) -> None:
        if isinstance(message, dict) and "id" in message and not _valid_id(message["id"]):
            await self.fail("invalid_messages", "it sent an id that is neither a whole number nor a text")
        elif isinstance(message, dict) and isinstance(message.get("method"), str):
            answer = self._dispatch(message)
            if "id" in message and answer is not None:
                await self._send({"jsonrpc": "2.0", "id": message["id"], **answer})
        elif isinstance(message, dict) and "id" in message and ("result" in message or "error" in message):
            future = self._pending.get(message["id"])
            if future is None or future.done():
                return  # an answer to a call that timed out, or a made-up id: nothing waits for it
            self._messages -= 1
            error = message.get("error")
            if error is None:
                future.set_result(message.get("result"))
            else:
                code = error.get("code") if isinstance(error, dict) else None
                text = error.get("message") if isinstance(error, dict) else None
                # A lone surrogate (a JavaScript text cut in an emoji) cannot be written to the database.
                text = str(text)[:200].encode(errors="replace").decode()
                future.set_exception(RpcError(code if isinstance(code, int) else INTERNAL_ERROR, text))
        else:
            await self.fail("invalid_messages", "it sent a message that is neither a call nor an answer")

    def _dispatch(self, message: dict) -> dict | None:
        """The answer to a call of the extension: the rate limit, the method, the permission, then the
        parameters and the method. None when the method is async: its task sends the answer."""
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
        if method.params is not None:
            try:
                params = method.params.model_validate(params)
            except ValidationError as exc:
                return _error(INVALID_PARAMS, _reason(exc))
        try:
            result = method.run(params)
        except Exception as exc:
            return self._failure(message["method"], exc)
        if not inspect.isawaitable(result):
            return {"result": result}
        task = asyncio.create_task(self._answer_later(message, result))
        self._answering.add(task)
        task.add_done_callback(self._answering.discard)
        return None

    async def _answer_later(self, message: dict, result: Any) -> None:
        try:
            answer = {"result": await result}
        except Exception as exc:
            answer = self._failure(message["method"], exc)
        if "id" in message:
            with contextlib.suppress(ExtensionFailed):  # `_send` already stopped the extension
                await self._send({"jsonrpc": "2.0", "id": message["id"], **answer})

    def _failure(self, method: str, exc: Exception) -> dict:
        if isinstance(exc, CommandRefused):
            return _error(STATE_REFUSED, str(exc), {"code": exc.code})
        log.error("extension %s: %s failed", self.extension_id, method, exc_info=exc)
        return _error(INTERNAL_ERROR, "internal error")

    async def _read_stderr(self) -> None:
        """Each line of stderr goes to the daemon log with the extension id, cut and escaped (%r).

        At most STDERR_RATE lines a second: a flood would fill the disk and hold the event loop. The
        first line past it is reported, the others of that second are dropped, and their count is
        logged when the next second starts or the reading ends.
        """
        buffer, window, kept, dropped = b"", self._clock(), 0, 0
        try:
            while chunk := await self.process.stderr.read(64 * 1024):
                buffer += chunk
                *lines, buffer = buffer.split(b"\n")
                buffer = buffer[-MAX_LINE:]  # a line without an end is never kept whole
                for line in lines:
                    if not line.strip():
                        continue
                    self._out_of_memory = self._out_of_memory or OUT_OF_MEMORY in line
                    if self._clock() - window >= 1.0:
                        self._report_dropped(dropped)
                        window, kept, dropped = self._clock(), 0, 0
                    if kept >= STDERR_RATE:
                        if not dropped:
                            log.warning(
                                "extension %s writes more than %d lines a second to stderr: the others are dropped",
                                self.extension_id,
                                STDERR_RATE,
                            )
                        dropped += 1
                        continue
                    kept += 1
                    text = line.removesuffix(b"\r").decode(errors="replace")[:STDERR_LINE]  # Windows ends with \r\n
                    log.info("extension %s: %r", self.extension_id, text)
                await asyncio.sleep(0)  # between two chunks, the requests of the daemon go first
        finally:
            self._report_dropped(dropped)

    def _report_dropped(self, dropped: int) -> None:
        if dropped:
            log.warning("extension %s: %d lines of stderr dropped", self.extension_id, dropped)


def _valid_id(value: Any) -> bool:
    """JSON-RPC ids are whole numbers or texts here: a list cannot be looked up, `true` is no number."""
    return isinstance(value, str) or (isinstance(value, int) and not isinstance(value, bool))


def _reason(error: ValidationError) -> str:
    """Why parameters are refused, without repeating their values."""
    reasons = (": ".join([*map(str, e["loc"]), e["msg"]]) for e in error.errors(include_url=False))
    return "; ".join(reasons)[:500]


def _error(code: int, message: str, data: dict | None = None) -> dict:
    return {"error": {"code": code, "message": message, **({"data": data} if data else {})}}
