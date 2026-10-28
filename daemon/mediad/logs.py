"""Event log: one readable line per event on the standard error, uvicorn's lines included.

Rule for every logger of the daemon: never a token, a pairing code, a source password or a media
path, and user-supplied text logged with %r so that a line break cannot forge a line.
"""

import logging

FORMAT = "%(asctime)s %(levelname)-7s %(name)s: %(message)s"
DATE_FORMAT = "%Y-%m-%d %H:%M:%S"


def setup(level: str) -> None:
    """Send every logger to the standard error with FORMAT; uvicorn must be started with log_config=None."""
    logging.basicConfig(level=level, format=FORMAT, datefmt=DATE_FORMAT, force=True)
