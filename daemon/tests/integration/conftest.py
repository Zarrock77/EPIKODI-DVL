import os
import select
import socket
import socketserver
import threading
from urllib.parse import urlsplit

import pytest


def pytest_collection_modifyitems(config, items):
    """`pytest -m integration` without the share fails, instead of passing with every test skipped."""
    if config.getoption("markexpr") == "integration" and not os.environ.get("MEDIAD_TEST_SHARE_URL"):
        raise pytest.UsageError("-m integration needs MEDIAD_TEST_SHARE_URL: start the demo share (compose.yaml)")


class _Pipe(socketserver.BaseRequestHandler):
    """Copies the bytes both ways between one daemon connection and the share, until one side closes."""

    def handle(self) -> None:
        with socket.create_connection(self.server.share) as share:
            other = {self.request: share, share: self.request}
            while not self.server.unplugged:
                ready, _, _ = select.select(list(other), [], [], 0.1)
                for side in ready:
                    data = side.recv(65536)
                    if not data:
                        return
                    other[side].sendall(data)


@pytest.fixture
def unpluggable_share():
    """The share URL through a local relay, and a function that stops the relay.

    Once stopped, its port refuses every connection, as the share's port does when its container
    stops: the daemon sees the share stopped, while the share keeps serving the other tests.
    """
    share = urlsplit(os.environ["MEDIAD_TEST_SHARE_URL"])
    relay = socketserver.ThreadingTCPServer(("127.0.0.1", 0), _Pipe)
    relay.daemon_threads = True
    relay.share, relay.unplugged = (share.hostname, share.port or 80), False
    relay_thread = threading.Thread(target=relay.serve_forever, kwargs={"poll_interval": 0.1})
    relay_thread.start()

    def unplug() -> None:
        if not relay.unplugged:
            relay.unplugged = True  # open pipes end within 0.1 s
            relay.shutdown()
            relay.server_close()  # the listening socket is closed: the port refuses connections

    yield share._replace(netloc=f"127.0.0.1:{relay.server_address[1]}").geturl(), unplug
    unplug()
