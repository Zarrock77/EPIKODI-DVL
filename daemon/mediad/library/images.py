"""Image cache (ADR 0005, section 4), docs/daemon/image-cache.md.

The enrichment links each item to an `image` row (`link`); `download` then fetches the two sizes of
every row that misses a file into `cache/images/` next to the database. A file is named after the
SHA-256 of its URL plus its extension, so the same image is never stored twice. Downloads run in a
worker thread; the rows are written on the event loop thread, like the rest of the library.

The cache is capped (`MEDIAD_IMAGE_CACHE_MB`): `evict` deletes the least recently used files after
the downloads and at startup, never inside a request. The rows stay, with empty file columns, and
the next download fetches them again.

A TMDB image is kept 6 months at most (ADR 0011): `download` fetches again the files of a row
fetched before `freshness.REFRESH_AFTER`, and `expire` deletes those that could not be in time.
"""

import asyncio
import hashlib
import ipaddress
import logging
import os
import re
import socket
import sqlite3
import tempfile
from dataclasses import dataclass
from datetime import datetime
from pathlib import Path, PurePosixPath
from typing import Literal
from urllib.parse import urlparse

import httpx

from .freshness import REFRESH_AFTER, stamp, utc_now
from .tmdb import IMAGES, image_sizes

log = logging.getLogger("mediad.images")

Size = Literal["thumb", "large"]
EMBEDDED = "embedded:"  # the url of a cover read from an audio file: `embedded:<sha256 of the bytes><suffix>`
NOW = "strftime('%Y-%m-%dT%H:%M:%fZ', 'now')"  # ISO 8601 in UTC, sorted as text
_SUFFIX = re.compile(r"\.[a-z0-9]{1,5}")
_FILE = re.compile(r"[0-9a-f]{64}(\.[a-z0-9]{1,5})?")  # the only names `file_for` serves
MAX_IMAGE_BYTES = 5 * 1024 * 1024  # a TMDB w780 image is a few hundred KB: a bigger body is not one of them


@dataclass(frozen=True)
class Saved:
    """A cover written to the cache folder by `save_embedded`, waiting for its row (`link_saved`)."""

    url: str
    file: str
    size: int


class ImageHostDown(Exception):
    """The image host cannot answer: the other downloads would wait for the timeout too."""


def folder_of(db_path: Path) -> Path:
    return db_path.parent / "cache" / "images"


def link(db: sqlite3.Connection, url: str | None) -> int | None:
    """The id of the image row of `url`, created when new; None without a URL."""
    # shortcut: a row no item points to any more stays until evicted; clean them up with the corrections (#104).
    if url is None:
        return None
    db.execute(f"INSERT INTO image (url, last_used_at) VALUES (?, {NOW}) ON CONFLICT (url) DO NOTHING", (url,))
    return db.execute("SELECT id FROM image WHERE url = ?", (url,)).fetchone()[0]


def file_name(url: str) -> str:
    suffix = PurePosixPath(urlparse(url).path).suffix.lower()
    return hashlib.sha256(url.encode()).hexdigest() + (suffix if _SUFFIX.fullmatch(suffix) else "")


def save_embedded(folder: Path, data: bytes, suffix: str) -> Saved:
    """Write a cover found in an audio file, once per content; off the event loop (the walk thread).

    It is stored as found, for both sizes (ADR 0005, section 4): no resizing.
    """
    url = f"{EMBEDDED}{hashlib.sha256(data).hexdigest()}{suffix}"
    path = folder / file_name(url)
    if not path.is_file():
        # A `.part` of its own: two sources indexed at the same time may save the same cover.
        part: Path | None = None
        try:
            with tempfile.NamedTemporaryFile(dir=folder, prefix=path.name + ".", suffix=".part", delete=False) as out:
                part = Path(out.name)
                out.write(data)
            try:
                os.replace(part, path)
            except OSError:  # Windows refuses a replace while another run replaces the same file
                if not path.is_file():
                    raise
        finally:  # a full disk, for example: the `.part` never stays behind
            if part is not None:
                part.unlink(missing_ok=True)
    return Saved(url, path.name, len(data))


def drop_unlinked(db: sqlite3.Connection, folder: Path, saved: list[Saved]) -> None:
    """Delete the saved covers that no image row took, so no file escapes the cap of `evict`."""
    # shortcut: a cover saved by two runs at the same time can be dropped by one just before the other
    # links it; its file then stays missing until its audio file is read again (docs/daemon/music.md).
    for cover in saved:
        if db.execute("SELECT 1 FROM image WHERE url = ?", (cover.url,)).fetchone() is None:
            (folder / cover.file).unlink(missing_ok=True)


def link_saved(db: sqlite3.Connection, saved: Saved) -> int:
    """The id of the image row of a saved cover; its file columns are set again if it was evicted."""
    db.execute(
        f"INSERT INTO image (url, thumb_file, large_file, bytes, last_used_at) VALUES (?, ?, ?, ?, {NOW}) "
        "ON CONFLICT (url) DO UPDATE SET thumb_file = excluded.thumb_file, large_file = excluded.large_file, "
        "bytes = excluded.bytes",
        (saved.url, saved.file, saved.file, saved.size),
    )
    return db.execute("SELECT id FROM image WHERE url = ?", (saved.url,)).fetchone()[0]


def _fetch(http: httpx.Client, url: str, folder: Path, again: bool = False) -> tuple[str, int] | None:
    """(file name, size) of `url` in `folder`, downloaded unless already there, or `again` (a refresh).

    None when the host has no such image, or answers something that is not one: another type (an HTML
    error page sent with a 200) or a body above MAX_IMAGE_BYTES. The body is streamed to a `.part`
    file of its own (a name no other download uses), never held whole in memory, and the `.part`
    never stays behind.
    """
    path = folder / file_name(url)
    if path.is_file() and not again:
        return path.name, path.stat().st_size
    part: Path | None = None
    try:
        with tempfile.NamedTemporaryFile(dir=folder, prefix=path.name + ".", suffix=".part", delete=False) as out:
            part = Path(out.name)  # a partial file is never served: `file_for` only opens `_FILE` names
            with http.stream("GET", url) as response:
                if response.status_code >= 500:
                    raise ImageHostDown(f"the image host answered {response.status_code}")
                if response.status_code != 200:
                    return None
                if not response.headers.get("content-type", "").startswith("image/"):
                    log.warning("image refused: the host answered %s", response.headers.get("content-type", "no type"))
                    return None
                for chunk in response.iter_bytes():
                    if out.tell() + len(chunk) > MAX_IMAGE_BYTES:
                        log.warning("image refused: larger than %d bytes", MAX_IMAGE_BYTES)
                        return None
                    out.write(chunk)
        os.replace(part, path)
    except httpx.HTTPError as exc:
        raise ImageHostDown(f"the image host cannot be reached ({type(exc).__name__})") from None
    finally:
        if part is not None:  # refused, cut, or the disk full: after os.replace there is none
            part.unlink(missing_ok=True)
    return path.name, path.stat().st_size


def _public(url: str) -> bool:
    """Whether every address of the host of `url` is a public one.

    A poster of an extension (#463) is fetched by the daemon, outside the sandbox: its host must not
    lead to this machine or to the local network.
    """
    try:
        found = socket.getaddrinfo(urlparse(url).hostname, 443, type=socket.SOCK_STREAM)
    except (OSError, UnicodeError) as exc:
        raise ImageHostDown(f"the image host cannot be found ({type(exc).__name__})") from None
    addresses = [ipaddress.ip_address(info[4][0].split("%")[0]) for info in found]
    return all(a.is_global and not a.is_multicast for a in addresses)


def _fetch_sizes(http: httpx.Client, url: str, folder: Path, again: bool) -> list[tuple[str, int] | None]:
    """The two sizes of an image. With `again`, a size the host no longer gives loses its old file, which
    no row would know of any more."""
    if url.startswith(IMAGES):
        sizes = image_sizes(url)
    else:  # one size only, stored for both
        # shortcut: the name is resolved again by the request (DNS rebinding); connect to the checked
        # address if an extension host is ever not trusted that far.
        if not _public(url):
            log.warning("image refused: its host is not a public address")
            return [None, None]
        sizes = {"thumb": url, "large": url}
    found = []
    for size in ("thumb", "large"):
        file = _fetch(http, sizes[size], folder, again)
        if file is None and again:
            (folder / file_name(sizes[size])).unlink(missing_ok=True)
        found.append(file)
    return found


def _total(db: sqlite3.Connection) -> int:
    return db.execute("SELECT coalesce(sum(bytes), 0) FROM image").fetchone()[0]


def _full_for(db: sqlite3.Connection, used: str, cap: int) -> bool:
    """The cache is full and holds no file used before `used`: fetching it would only push out a more recent one."""
    total, oldest = db.execute(
        "SELECT coalesce(sum(bytes), 0), min(last_used_at) FROM image WHERE bytes > 0"
    ).fetchone()
    return total >= cap and used <= oldest


async def download(
    db: sqlite3.Connection, http: httpx.Client, folder: Path, cap: int, now: datetime | None = None
) -> bool:
    """Fetch the files the image rows miss, and again those fetched before REFRESH_AFTER (ADR 0011), most
    recently used first, while they earn a place under `cap` bytes. `now` dates them (default: the clock).

    An evicted image comes back once it was asked again (`file_for`); without that, it would be
    evicted again right after. False when the host is down: the rest waits for the next run.
    """
    # shortcut: a size the host refused (404, not an image, above MAX_IMAGE_BYTES) keeps its column
    # empty, so it is asked again at every run; mark refused images in the table if it costs too much.
    # shortcut: an embedded cover has no host to fetch it from again: once evicted it stays missing until
    # its audio file changes or is renamed and is read again (docs/daemon/music.md).
    down: set[str] = set()  # the hosts of extensions that failed in this run
    moment = now or utc_now()
    old = stamp(moment - REFRESH_AFTER)
    rows = db.execute(
        "SELECT id, url, last_used_at, coalesce(fetched_at < ?, 0) FROM image "
        "WHERE (thumb_file IS NULL OR large_file IS NULL OR fetched_at < ?) "
        f"AND url NOT LIKE '{EMBEDDED}%' ORDER BY last_used_at DESC, id",
        (old, old),
    ).fetchall()
    for image_id, url, used, again in rows:
        if _full_for(db, used, cap):  # the next rows are older still
            break
        host = urlparse(url).netloc
        if host in down:
            continue
        try:
            thumb, large = await asyncio.to_thread(_fetch_sizes, http, url, folder, bool(again))
        except (ImageHostDown, OSError) as exc:
            if isinstance(exc, ImageHostDown) and not url.startswith(IMAGES):
                log.warning("images of one host skipped: %s", exc)  # the other hosts are still asked
                down.add(host)
                continue
            log.warning("image downloads stopped: %s", exc)
            return False
        db.execute(
            "UPDATE image SET thumb_file = ?, large_file = ?, bytes = ?, fetched_at = ? WHERE id = ?",
            (
                thumb and thumb[0],
                large and large[0],
                sum(dict(f for f in (thumb, large) if f).values()),
                stamp(moment) if (thumb or large) and url.startswith(IMAGES) else None,  # TMDB's only
                image_id,
            ),
        )
    return True


def _drop(db: sqlite3.Connection, folder: Path, image_id: int, thumb: str | None, large: str | None) -> int:
    """Delete the files of one image and empty its file columns; the bytes left on disk: 0, unless a file
    cannot be deleted now (being sent, on Windows), which goes the next time."""
    try:
        for column, name in (("thumb_file", thumb), ("large_file", large)):
            if name and _FILE.fullmatch(name):
                (folder / name).unlink(missing_ok=True)
            # Each column empties with its file: a size whose file is gone is fetched again by `download`.
            db.execute(f"UPDATE image SET {column} = NULL WHERE id = ?", (image_id,))
    except OSError as exc:
        log.warning("image %d: a file stays for now: %s", image_id, type(exc).__name__)
        # A size already deleted no longer counts, so that the next images are not evicted for it.
        left = sum((folder / n).stat().st_size for n in (thumb, large) if n and (folder / n).is_file())
        db.execute("UPDATE image SET bytes = ? WHERE id = ?", (left, image_id))
        return left
    db.execute("UPDATE image SET bytes = 0 WHERE id = ?", (image_id,))
    return 0


def evict(db: sqlite3.Connection, folder: Path, cap: int) -> int:
    """Delete the least recently used files until the cache holds at most `cap` bytes; the number of images evicted."""
    total, evicted = _total(db), 0
    for image_id, thumb, large, size in db.execute(
        "SELECT id, thumb_file, large_file, bytes FROM image WHERE bytes > 0 ORDER BY last_used_at, id"
    ).fetchall():
        if total <= cap:
            break
        left = _drop(db, folder, image_id, thumb, large)
        total -= size - left
        evicted += not left
    if evicted:
        log.info("image cache: %d images evicted, %d bytes kept", evicted, total)
    return evicted


def expire(db: sqlite3.Connection, folder: Path, before: str) -> int:
    """Delete the files of the TMDB images fetched before `before` (ADR 0011); the number of images emptied.

    Their rows stay, like those of evicted images: the next download fetches them again.
    """
    emptied = 0
    for image_id, thumb, large in db.execute(
        "SELECT id, thumb_file, large_file FROM image WHERE url LIKE ? AND fetched_at < ?", (IMAGES + "%", before)
    ).fetchall():
        if not _drop(db, folder, image_id, thumb, large):
            db.execute("UPDATE image SET fetched_at = NULL WHERE id = ?", (image_id,))
            emptied += 1
    return emptied


def file_for(db: sqlite3.Connection, folder: Path, image_id: int, size: Size) -> Path | None:
    """The file of one size of an image, None when it was never fetched or was evicted; marks the image used."""
    # `size` is a Literal, so only thumb_file or large_file reach the SQL.
    row = db.execute(f"SELECT {size}_file FROM image WHERE id = ?", (image_id,)).fetchone()
    if row is None:
        return None
    db.execute(f"UPDATE image SET last_used_at = {NOW} WHERE id = ?", (image_id,))
    if row[0] is None or not _FILE.fullmatch(row[0]):  # only a name this module wrote: never a path
        return None
    path = folder / row[0]
    return path if path.is_file() else None
