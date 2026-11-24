"""Paths inside a source, as a scan returns them."""

import re
from urllib.parse import unquote

_FORBIDDEN_IN_PATH = re.compile(r"[\\\x00-\x1f\x7f]|://")  # backslash, control characters, a scheme


def clean_relative_path(path: str) -> bool:
    """True for a path as returned by a scan: starts with "/", stays inside the source."""
    if not path.startswith("/") or _FORBIDDEN_IN_PATH.search(path):
        return False
    try:
        path.encode()  # a lone surrogate cannot be sent upstream
    except UnicodeEncodeError:
        return False
    decoded = unquote(path)  # "%2e%2e" must not slip through
    return not _FORBIDDEN_IN_PATH.search(decoded) and not {"..", "."} & set(decoded.split("/"))
