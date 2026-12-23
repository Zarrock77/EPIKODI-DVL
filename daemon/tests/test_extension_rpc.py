"""The JSON-RPC channel with an extension process, tested with a fake child written in Python (#382)."""

import asyncio
import logging
import re
import sys
from pathlib import Path

import pytest

from mediad.extensions import rpc
from mediad.extensions.rpc import Channel, ExtensionFailed, Method

FAKE = Path(__file__).with_name("fake_extension.py")
METHODS = {
    "dvl.version": Method(None, lambda params: {"protocol": "1"}),
    "library.search": Method("library.read", lambda params: []),
}


def _run(body, permissions=(), clock=None):
    """Run `body(channel, failures)` against a fresh fake child; the child is always gone afterwards.
    `failures` holds the (reason, detail) given to `on_failure`."""

    async def main():
        process = await asyncio.create_subprocess_exec(
            sys.executable, str(FAKE), stdin=-1, stdout=-1, stderr=-1, limit=rpc.MAX_LINE + 2
        )
        failures = []
        kwargs = {"clock": clock} if clock else {}
        channel = Channel(
            process, "org.dvl.fake", list(permissions), METHODS, lambda *why: failures.append(why), **kwargs
        )
        try:
            return await body(channel, failures)
        finally:
            await channel.close()
            assert process.returncode is not None

    return asyncio.run(main())


def test_a_call_gets_its_answer():
    async def body(channel, failures):
        assert await channel.call("echo", {"a": [1, "é"]}) == {"a": [1, "é"]}
        assert await channel.call("echo") == {}
        assert failures == []

    _run(body)


def test_a_call_without_an_answer_kills_the_process():
    async def body(channel, failures):
        with pytest.raises(ExtensionFailed, match="no answer to hang in 0.5 s"):
            await channel.call("hang", timeout=0.5)
        assert channel.process.returncode is not None
        assert failures == [("no_answer", "no answer to hang in 0.5 s")]
        with pytest.raises(ExtensionFailed):  # nothing more goes through a failed channel
            await channel.call("echo")

    _run(body)


@pytest.mark.parametrize(
    ("method", "params", "reason", "detail"),
    [
        ("big", {"size": rpc.MAX_LINE + 10}, "invalid_messages", "a message is longer than 1048576 bytes"),
        ("garbage", {}, "invalid_messages", "its output is not JSON (write logs to stderr)"),
        ("exit", {}, "crashed", "it exited with code 4"),
    ],
)
def test_a_broken_extension_is_killed(method, params, reason, detail):
    async def body(channel, failures):
        with pytest.raises(ExtensionFailed, match=re.escape(detail)):
            await channel.call(method, params)
        assert failures == [(reason, detail)]

    _run(body)


def test_every_call_of_the_extension_is_checked_against_its_permissions():
    async def body(channel, failures):
        answers = await channel.call("ask", {"method": "dvl.version", "count": 1})
        assert answers == [{"protocol": "1"}]
        denied = await channel.call("ask", {"method": "library.search", "count": 1})
        assert denied == [{"code": -32001, "message": "permission denied", "data": {"permission": "library.read"}}]
        unknown = await channel.call("ask", {"method": "files.read", "count": 1})
        assert unknown[0]["code"] == -32601

    _run(body)


def test_a_granted_permission_lets_the_call_through():
    async def body(channel, failures):
        assert await channel.call("ask", {"method": "library.search", "count": 1}) == [[]]

    _run(body, permissions=["library.read"])


def test_more_than_20_calls_a_second_are_refused():
    now = [0.0]

    async def body(channel, failures):
        answers = await channel.call("ask", {"method": "dvl.version", "count": 25})
        assert [a.get("code") for a in answers] == [None] * 20 + [-32002] * 5
        now[0] = 1.0  # a second later the extension may call again
        assert await channel.call("ask", {"method": "dvl.version", "count": 1}) == [{"protocol": "1"}]

    _run(body, clock=lambda: now[0])


def test_more_than_1000_messages_in_a_second_kill_the_process():
    async def body(channel, failures):
        # An answer the daemon waits for does not count: what the daemon asks cannot stop an extension.
        for _ in range(3):
            await asyncio.gather(*(channel.call("echo", {"x": 1}) for _ in range(500)))
        assert failures == []
        with pytest.raises(ExtensionFailed):
            await channel.call("raw", {"line": "\n" * rpc.MAX_MESSAGES})  # the empty ones count too
        assert failures == [("invalid_messages", "it sends more than 1000 messages a second")]
        assert channel.process.returncode is not None

    _run(body, clock=lambda: 0.0)


def test_the_messages_are_counted_second_by_second():
    now = [0.0]

    async def body(channel, failures):
        for second in range(3):
            now[0] = float(second)
            await channel.call("ask", {"method": "dvl.version", "count": 900})
        assert failures == []

    _run(body, clock=lambda: now[0])


def test_stderr_goes_to_the_log_with_the_extension_id(caplog):
    async def body(channel, failures):
        await channel.call("stderr", {"text": "hello\rforged line"})
        for _ in range(50):  # stderr is read on its own
            if "hello" in caplog.text:
                break
            await asyncio.sleep(0.02)

    with caplog.at_level(logging.INFO, logger="mediad.extensions"):
        _run(body)
    assert "extension org.dvl.fake: 'hello\\rforged line'" in caplog.text


def test_an_extension_that_never_reads_its_input_cannot_hold_a_call_or_a_stop(monkeypatch):
    monkeypatch.setattr(rpc, "SEND_TIMEOUT", 0.5)
    monkeypatch.setattr(rpc, "MAX_MESSAGES", 1_000_000)  # the full pipe is what stops it here

    async def body(channel, failures):
        with pytest.raises(ExtensionFailed):
            await channel.call("flood", timeout=30)  # the answers to its calls fill the pipe
        assert failures == [("no_answer", "it does not read its input (0.5 s)")]
        assert channel.process.returncode is not None

    _run(body)


def test_notifications_past_the_queue_kill_the_process_without_waiting():
    async def body(channel, failures):
        for _ in range(rpc.NOTIFY_QUEUE + 1):  # no await: nothing is written meanwhile
            channel.notify("playback.paused", {"position_ms": 1}, "playback.read")
        async with asyncio.timeout(5):  # the failure runs on its own task
            while not failures:
                await asyncio.sleep(0.01)
        assert channel.process.returncode is not None
        assert failures == [("no_answer", "it does not read its input (32 messages waiting)")]
        await asyncio.sleep(0)
        assert channel._writer.done()

    _run(body, permissions=["playback.read"])


def test_a_stop_ends_within_its_grace_whatever_the_extension_does(monkeypatch):
    monkeypatch.setattr(rpc, "MAX_MESSAGES", 1_000_000)

    async def body(channel, failures):
        flood = asyncio.create_task(channel.call("flood", timeout=30))
        await asyncio.sleep(0.5)  # the pipe is full: the reader waits to answer
        started = asyncio.get_running_loop().time()
        await channel.stop(1.0)
        assert asyncio.get_running_loop().time() - started < 3
        assert channel.process.returncode is not None and failures == []
        with pytest.raises(ExtensionFailed):
            await flood

    _run(body)


def test_a_flood_on_stderr_is_cut_to_its_rate(caplog):
    async def body(channel, failures):
        await channel.call("stderr_flood", {"count": 5000})
        for _ in range(100):
            if "the others are dropped" in caplog.text:
                break
            await asyncio.sleep(0.05)

    with caplog.at_level(logging.INFO, logger="mediad.extensions"):
        _run(body)
    assert caplog.text.count("extension org.dvl.fake: 'x'") <= 2 * rpc.STDERR_RATE  # at most two windows
    assert "lines a second to stderr: the others are dropped" in caplog.text
    assert "lines of stderr dropped" in caplog.text  # the count, at the latest when the reading ends


@pytest.mark.parametrize(
    "line",
    [
        '{"jsonrpc": "2.0", "id": [1], "result": 1}',  # an id that cannot be looked up
        '{"jsonrpc": "2.0", "id": true, "method": "dvl.version"}',
        "[" * 100_000 + "]" * 100_000,  # nested too deep for the parser
    ],
)
def test_a_message_the_reader_cannot_handle_kills_the_extension(line):
    async def body(channel, failures):
        with pytest.raises(ExtensionFailed):
            await channel.call("raw", {"line": line}, timeout=5)
        assert [reason for reason, _ in failures] == ["invalid_messages"] and channel.process.returncode is not None

    _run(body)


def test_an_id_holding_a_lone_surrogate_is_answered_without_breaking_the_channel():
    async def body(channel, failures):
        with pytest.raises(ExtensionFailed):  # `raw` never answers the call itself
            await channel.call("raw", {"line": r'{"jsonrpc": "2.0", "id": "\ud800", "method": "dvl.version"}'}, 1)
        assert failures == [("no_answer", "no answer to raw in 1 s")]  # not a reader that died on the echo of the id

    _run(body)
