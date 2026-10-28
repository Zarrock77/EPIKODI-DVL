import io
import types

from mediad.__main__ import exit_when_closed


def test_server_stops_when_the_stdin_pipe_is_closed():
    server = types.SimpleNamespace(should_exit=False)

    exit_when_closed(io.BytesIO(b""), server)  # EOF: the parent is gone

    assert server.should_exit
