import logging
import os
import sys
import threading

import uvicorn

# Absolute import and a factory object (not a "module:name" string): PyInstaller runs this file as a
# plain script and cannot see a module that is only imported by name at run time.
from mediad.api.app import create_app_from_env, listen_address


def exit_when_closed(stream, server: uvicorn.Server) -> None:
    """Blocks until `stream` reaches EOF, then stops `server` cleanly (the lifespan unregisters mDNS)."""
    stream.read()
    server.should_exit = True


if __name__ == "__main__":
    # Loopback by default; MEDIAD_HOST opens it to the network (requests are authenticated, see auth.py).
    logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(name)s: %(message)s")
    host, port = listen_address()
    server = uvicorn.Server(uvicorn.Config(create_app_from_env, factory=True, host=host, port=port))
    # The desktop app keeps our stdin open; when it dies, even by a crash, the OS closes the pipe.
    if os.environ.get("MEDIAD_EXIT_WITH_PARENT") == "1":
        threading.Thread(target=exit_when_closed, args=(sys.stdin.buffer, server), daemon=True).start()
    server.run()
