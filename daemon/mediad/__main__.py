import logging
import sqlite3
import sys
import threading

import uvicorn

# Absolute imports: PyInstaller runs this file as a plain script, outside of the package.
from mediad import config, logs
from mediad.api.app import create_app_from_settings
from mediad.db import DatabaseTooNew
from mediad.library.credentials import KeyFileError


def exit_when_closed(stream, server: uvicorn.Server) -> None:
    """Blocks until `stream` reaches EOF, then stops `server` cleanly (the lifespan unregisters mDNS)."""
    stream.read()
    server.should_exit = True


def main() -> int:
    try:
        settings = config.load()
    except config.ConfigError as exc:
        print(f"mediad: {exc}", file=sys.stderr)
        return 2
    logs.setup(settings.log_level)
    try:
        app = create_app_from_settings(settings)
    # A newer, damaged or unreadable database, a failed migration, or a damaged secret.key (ADR 0008).
    except (DatabaseTooNew, sqlite3.Error, KeyFileError) as exc:
        logging.getLogger("mediad").error("cannot start: %s", exc)
        return 1
    # Loopback by default; MEDIAD_HOST opens it to the network (requests are authenticated, see api/auth.py).
    # log_config=None: uvicorn's loggers keep the format set by logs.setup.
    server = uvicorn.Server(uvicorn.Config(app, host=settings.host, port=settings.port, log_config=None))
    # The desktop app keeps our stdin open; when it dies, even by a crash, the OS closes the pipe.
    if settings.exit_with_parent:
        threading.Thread(target=exit_when_closed, args=(sys.stdin.buffer, server), daemon=True).start()
    server.run()
    return 0


if __name__ == "__main__":
    sys.exit(main())
