import os
import socket
import threading
import time
from pathlib import Path

import pytest
from cheroot import wsgi
from wsgidav.wsgidav_app import WsgiDAVApp

from mediad.extensions.runtime import find_deno


@pytest.fixture(autouse=True)
def _database_in_tmp(tmp_path, monkeypatch):
    """create_app_from_env never writes to the real home folder during the tests."""
    monkeypatch.setenv("MEDIAD_DB", str(tmp_path / "mediad.db"))


@pytest.fixture
def webdav_url(tmp_path):
    """A real WebDAV server serving a small media tree, bound to a free local port.

    The library root is the folder "My Media": a source URL with a space in its path, which
    servers answer with percent-encoded paths. (wsgidav itself cannot serve a share whose
    own name has a space, hence the sub folder.)
    """
    library = tmp_path / "My Media"
    (library / "Films").mkdir(parents=True)
    (library / "Films" / "Big.Buck.Bunny.2008.1080p.mkv").write_bytes(b"x" * 10)
    (library / "Films" / "notes.txt").write_text("not a video")
    (library / "Series" / "Some Show").mkdir(parents=True)
    (library / "Series" / "Some Show" / "some.show.S01E02.mp4").write_bytes(b"y" * 20)
    (library / "Café 1x03.mkv").write_bytes(b"z")  # non-ASCII name, other episode syntax

    app = WsgiDAVApp(
        {
            "provider_mapping": {"/media": str(tmp_path)},
            "simple_dc": {"user_mapping": {"*": True}},
            "verbose": 0,
            "logging": {"enable": False},
        }
    )
    with socket.socket() as s:
        s.bind(("127.0.0.1", 0))
        port = s.getsockname()[1]
    server = wsgi.Server(("127.0.0.1", port), app)
    thread = threading.Thread(target=server.safe_start, daemon=True)
    thread.start()
    for _ in range(50):  # wait until the port accepts connections
        try:
            socket.create_connection(("127.0.0.1", port), timeout=0.1).close()
            break
        except OSError:
            time.sleep(0.1)
    yield f"http://127.0.0.1:{port}/media/My%20Media"
    server.stop()


@pytest.fixture
def deno():
    """The pinned Deno binary (MEDIAD_DENO, else daemon/bin); the test is skipped without it."""
    configured = os.environ.get("MEDIAD_DENO")
    path = find_deno(Path(configured) if configured else None)
    if path is None:
        pytest.skip("Deno is not installed: run `uv run python scripts/install_deno.py` (or set MEDIAD_DENO)")
    return path
