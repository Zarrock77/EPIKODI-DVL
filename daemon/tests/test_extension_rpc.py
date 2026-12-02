"""The JSON-RPC channel with an extension process, tested with a fake child written in Python (#382)."""

import asyncio
import logging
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
    """Run `body(channel, failures)` against a fresh fake child; the child is always gone afterwards."""

    async def main():
        process = await asyncio.create_subprocess_exec(
            sys.executable, str(FAKE), stdin=-1, stdout=-1, stderr=-1, limit=rpc.MAX_LINE + 2
        )
        failures = []
        kwargs = {"clock": clock} if clock else {}
        channel = Channel(process, "org.dvl.fake", list(permissions), METHODS, failures.append, **kwargs)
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
        assert failures == ["no answer to hang in 0.5 s"]
        with pytest.raises(ExtensionFailed):  # nothing more goes through a failed channel
            await channel.call("echo")

    _run(body)


@pytest.mark.parametrize(
    ("method", "params", "reason"),
    [
        ("big", {"size": rpc.MAX_LINE + 10}, "a message is longer than 1048576 bytes"),
        ("garbage", {}, "its output is not JSON (write logs to stderr)"),
        ("exit", {}, "it exited with code 4"),
    ],
)
def test_a_broken_extension_is_killed(method, params, reason):
    async def body(channel, failures):
        with pytest.raises(ExtensionFailed, match=reason.replace("(", r"\(").replace(")", r"\)")):
            await channel.call(method, params)
        assert failures == [reason]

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
