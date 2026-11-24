"""Image cache (ADR 0005, section 4), docs/daemon/image-cache.md.

The enrichment links each item to an `image` row (`link`); `download` then fetches the two sizes of
every row that misses a file into `cache/images/` next to the database. A file is named after the
SHA-256 of its URL plus its extension, so the same image is never stored twice. Downloads run in a
worker thread; the rows are written on the event loop thread, like the rest of the library.
"""

import asyncio
import hashlib
import logging
import os
import re
import sqlite3
from pathlib import Path, PurePosixPath
from typing import Literal
from urllib.parse import urlparse

import httpx

from .tmdb import image_sizes

log = logging.getLogger("mediad.images")

Size = Literal["thumb", "large"]
NOW = "strftime('%Y-%m-%dT%H:%M:%fZ', 'now')"  # ISO 8601 in UTC, sorted as text
_SUFFIX = re.compile(r"\.[a-z0-9]{1,5}")
_FILE = re.compile(r"[0-9a-f]{64}(\.[a-z0-9]{1,5})?")  # the only names `file_for` serves


class ImageHostDown(Exception):
    """The image host cannot answer: the other downloads would wait for the timeout too."""


def folder_of(db_path: Path) -> Path:
    return db_path.parent / "cache" / "images"


def link(db: sqlite3.Connection, url: str | None) -> int | None:
    """The id of the image row of `url`, created when new; None without a URL."""
    if url is None:
        return None
    db.execute(f"INSERT INTO image (url, last_used_at) VALUES (?, {NOW}) ON CONFLICT (url) DO NOTHING", (url,))
    return db.execute("SELECT id FROM image WHERE url = ?", (url,)).fetchone()[0]


def file_name(url: str) -> str:
    suffix = PurePosixPath(urlparse(url).path).suffix.lower()
    return hashlib.sha256(url.encode()).hexdigest() + (suffix if _SUFFIX.fullmatch(suffix) else "")


def _fetch(http: httpx.Client, url: str, folder: Path) -> tuple[str, int] | None:
    """(file name, size) of `url` in `folder`, downloaded unless already there; None when the host has no such image."""
    path = folder / file_name(url)
    if not path.is_file():
        try:
            response = http.get(url)
        except httpx.HTTPError as exc:
            raise ImageHostDown(f"the image host cannot be reached ({type(exc).__name__})") from None
        if response.status_code >= 500:
            raise ImageHostDown(f"the image host answered {response.status_code}")
        if response.status_code != 200:
            return None
        part = path.with_name(path.name + ".part")  # a partial file is never served
        part.write_bytes(response.content)
        os.replace(part, path)
    return path.name, path.stat().st_size


def _fetch_sizes(http: httpx.Client, url: str, folder: Path) -> list[tuple[str, int] | None]:
    sizes = image_sizes(url)
    return [_fetch(http, sizes[size], folder) for size in ("thumb", "large")]


async def download(db: sqlite3.Connection, http: httpx.Client, folder: Path) -> bool:
    """Fetch the files the image rows miss. False when the host is down: the rest waits for the next run."""
    rows = db.execute(
        "SELECT id, url FROM image WHERE thumb_file IS NULL OR large_file IS NULL ORDER BY last_used_at DESC, id"
    ).fetchall()
    for image_id, url in rows:
        try:
            thumb, large = await asyncio.to_thread(_fetch_sizes, http, url, folder)
        except (ImageHostDown, OSError) as exc:
            log.warning("image downloads stopped: %s", exc)
            return False
        db.execute(
            "UPDATE image SET thumb_file = ?, large_file = ?, bytes = ? WHERE id = ?",
            (thumb and thumb[0], large and large[0], sum(f[1] for f in (thumb, large) if f), image_id),
        )
    return True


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
