import argparse
import getpass
import logging
import sqlite3
import sys
import threading
from collections.abc import Sequence
from contextlib import closing

import uvicorn

# Absolute imports: PyInstaller runs this file as a plain script, outside of the package.
from mediad import config, logs
from mediad.api.app import create_app_from_settings
from mediad.db import DatabaseTooNew, connect
from mediad.library.credentials import KeyFileError
from mediad.profiles.parental import replace_pin, valid_pin


def exit_when_closed(stream, server: uvicorn.Server) -> None:
    """Blocks until `stream` reaches EOF, then stops `server` cleanly (the lifespan unregisters mDNS)."""
    stream.read()
    server.should_exit = True


def set_child_code(settings: config.Settings, name: str) -> int:
    """`mediad set-child-code NAME`: the way out of a forgotten code, for who can use this computer.

    It asks for a new code and works while the daemon runs, which reads the code at every request.
    """

    def failed(reason: str) -> int:
        print(f"mediad: {reason}", file=sys.stderr)
        return 1

    if not settings.db_path.exists():  # connect would create an empty one
        return failed(f"there is no database at {settings.db_path} (MEDIAD_DB)")
    pin = getpass.getpass(f"New code for {name} (4 digits): ")  # asked for, so it is not in the shell history
    if not valid_pin(pin):
        return failed("the code must be 4 digits")
    if getpass.getpass("The same code again: ") != pin:
        return failed("the two codes differ, nothing was changed")
    try:
        with closing(connect(str(settings.db_path))) as db:
            changed = replace_pin(db, name, pin)
    except sqlite3.Error as exc:
        return failed(f"the code cannot be saved: {exc}")
    if not changed:
        return failed(f"there is no child profile named {name}")
    print(f"{name} has a new code.")
    return 0


def main(arguments: Sequence[str] = ()) -> int:
    parser = argparse.ArgumentParser(prog="mediad", description="The DVL daemon; without a command, it starts.")
    commands = parser.add_subparsers(dest="command")
    command = commands.add_parser("set-child-code", help="replace the forgotten code of a child profile")
    command.add_argument("name", help="the name of the child profile")
    options = parser.parse_args(arguments)
    try:
        settings = config.load()
    except config.ConfigError as exc:
        print(f"mediad: {exc}", file=sys.stderr)
        return 2
    if options.command == "set-child-code":
        return set_child_code(settings, options.name)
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
    sys.exit(main(sys.argv[1:]))
