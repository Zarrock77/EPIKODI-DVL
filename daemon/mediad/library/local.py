"""A folder of this machine read like a WebDAV share: the same entries, so the scan diff is the same."""

import hashlib
import os
from collections.abc import Iterator
from pathlib import Path

from .webdav import Entry, fingerprint_ranges


class LocalError(Exception):
    """The root folder of a local source cannot be read."""


def walk(root: str, errors: list[str] | None = None) -> Iterator[Entry]:
    """Yield every file below `root`, with a path relative to it ("/Films/a.mkv").

    A link (symlink or junction) whose target is outside the root is skipped, never followed; a
    folder reached twice through links inside the root is walked once. A sub folder that cannot be
    read is skipped and its error added to `errors` when given (otherwise it raises LocalError like
    the root).
    """
    try:
        base = Path(root).resolve(strict=True)
    except OSError as exc:
        raise LocalError("the folder cannot be read") from exc
    visited: set[Path] = set()

    def skipped(rel: str, exc: OSError) -> None:
        message = f"{rel.rstrip('/') or '/'} cannot be read ({exc.strerror or type(exc).__name__})"
        if errors is None or rel == "/":
            raise LocalError(message) from exc
        errors.append(message)

    def visit(folder: Path, rel: str) -> Iterator[Entry]:
        visited.add(folder)
        try:
            with os.scandir(folder) as listing:
                children = sorted(listing, key=lambda child: child.name)
        except OSError as exc:
            skipped(rel, exc)
            return
        for child in children:
            path = rel + child.name
            try:
                real = Path(child.path).resolve(strict=True)
                if not real.is_relative_to(base):
                    continue  # a link that leaves the source
                if real.is_dir():
                    if real not in visited:
                        yield from visit(real, path + "/")
                    continue
                if not real.is_file():
                    continue  # a device, a socket...
                stat = real.stat()
            except OSError as exc:
                if child.is_dir():  # its files were not seen: the walk is incomplete
                    skipped(path, exc)
                continue  # otherwise a broken link, or a file gone since the listing
            yield Entry(path=path, is_dir=False, size=stat.st_size, mtime=str(stat.st_mtime_ns))

    yield from visit(base, "/")


def resolve(root: str, path: str) -> Path | None:
    """The file at `path` (as a walk yields it) with its links resolved; None if missing or outside `root`.

    Raises OSError when the disk answers something else than "not found" (a permission, for example).
    """
    try:
        base = Path(root).resolve(strict=True)
        real = (base / path.lstrip("/")).resolve(strict=True)
    except (FileNotFoundError, NotADirectoryError):
        return None
    # The same check as the walk: a link inside the source that points outside it is not part of it.
    return real if real.is_relative_to(base) and real.is_file() else None


def fingerprint(root: str, entry: Entry) -> str | None:
    """The fingerprint of webdav.fingerprint, read from the disk; None for an empty or unreadable file."""
    if entry.size <= 0:
        return None
    digest = hashlib.sha256(str(entry.size).encode())
    try:
        with open(Path(root) / entry.path.lstrip("/"), "rb") as file:
            for start, end in fingerprint_ranges(entry.size):
                file.seek(start)
                chunk = file.read(end - start + 1)
                if len(chunk) != end - start + 1:
                    return None  # the file shrank since the walk
                digest.update(chunk)
    except OSError:
        return None
    return digest.hexdigest()


def subfolders(folder: Path) -> list[Path]:
    """The folders directly inside `folder`, sorted by name; never a file. Raises OSError."""

    def is_dir(child: os.DirEntry) -> bool:
        try:
            return child.is_dir()
        except OSError:
            return False

    with os.scandir(folder) as listing:
        return sorted((Path(child.path) for child in listing if is_dir(child)), key=lambda p: p.name.lower())


def roots() -> list[str]:
    """Where a folder picker starts: the drives on Windows, "/" elsewhere."""
    return os.listdrives() if os.name == "nt" else ["/"]
