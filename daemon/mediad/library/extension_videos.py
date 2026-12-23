"""The videos of a `source` extension (#463): ask for them, check each one, write them to the catalogue.

`listing` reads every page of `source.list` (ADR 0006, note of #458) and `save` writes the result as
normal movie rows, so that the grids, Home, the resume points and the child profile work as they are.
The addresses are checked here: only `https` on a host the user accepted. docs/daemon/indexing.md.
"""

import logging
import sqlite3
from collections.abc import Awaitable, Callable, Iterable
from datetime import UTC, datetime
from typing import Annotated, Any, Literal
from urllib.parse import urlsplit

from pydantic import AfterValidator, BaseModel, ConfigDict, Field, ValidationError, ValidationInfo

from ..extensions.manifest import NETWORK, shown_text
from . import images
from .catalogue import sort_title
from .index import Changes

log = logging.getLogger("mediad.extensions")

MAX_PAGE = 100  # videos in one page
MAX_VIDEOS = 10_000  # videos of one listing; the ones past it are not read
MAX_PAGES = 200  # an extension that always gives a next page stops here
MAX_URL = 2000


class BadListing(Exception):
    """The answer of `source.list` is not a page: nothing of this listing is kept."""


def accepted_hosts(permissions: Iterable[str]) -> set[str]:
    """The hosts of the accepted `network:<host>` permissions: the `context` an `Address` is checked with."""
    return {p.removeprefix(NETWORK) for p in permissions if p.startswith(NETWORK)}


def _address(value: str, info: ValidationInfo) -> str:
    """An `https` address, port 443, on a host of `info.context` (the accepted `network:` permissions).

    The whole authority is compared, not the parsed host name: a user, a port or a backslash that
    another reader of the URL would understand differently is refused.
    """
    plain = len(value) <= MAX_URL and value.isascii() and value.isprintable() and not set(value) & set(" \\")
    hosts = info.context
    parts = urlsplit(value) if plain else None
    if parts is None or parts.scheme != "https" or parts.netloc not in {*hosts, *(f"{h}:443" for h in hosts)}:
        raise ValueError("must be an https address on a host the extension may reach (network:<host>)")
    return value


Address = Annotated[str, AfterValidator(_address)]


class Video(BaseModel):
    model_config = ConfigDict(extra="forbid", strict=True)

    id: Annotated[str, shown_text(128)]
    title: Annotated[str, shown_text(200)]
    url: Address
    license: Annotated[str, shown_text(100)]
    author: Annotated[str, shown_text(200)]
    year: int | None = Field(None, ge=1870, le=2100)
    duration_ms: int | None = Field(None, gt=0, le=2**53)
    synopsis: Annotated[str, shown_text(2000, multiline=True)] | None = None
    age_rating: Literal[0, 10, 12, 16, 18] | None = None
    rating: float | None = Field(None, ge=0, le=10, allow_inf_nan=False)
    poster: Address | None = None


class _Page(BaseModel):
    model_config = ConfigDict(extra="forbid", strict=True)

    videos: list[Any] = Field(max_length=MAX_PAGE)  # each one is checked on its own
    next_cursor: str | None = Field(max_length=1000)


async def listing(
    ask: Callable[[dict], Awaitable[Any]], extension_id: str, permissions: list[str], seen: Callable[[int], None]
) -> list[Video]:
    """Every valid video, page by page (`ask` sends the parameters of `source.list`), each id once.

    An invalid video is logged and skipped. BadListing for an answer that is not a page, and for
    an extension that never ends.
    """
    hosts = accepted_hosts(permissions)
    found: dict[str, Video] = {}
    cursor = None
    for _ in range(MAX_PAGES):
        try:
            page = _Page.model_validate(await ask({"cursor": cursor}))
        except ValidationError:
            raise BadListing("source.list did not answer a page of videos") from None
        for raw in page.videos:
            try:
                video = Video.model_validate(raw, context=hosts)
            except ValidationError as exc:  # the field names only: the values are the extension's
                fields = sorted({str(e["loc"][0]) if e["loc"] else "video" for e in exc.errors()})
                log.warning("extension %s: a video is skipped, wrong %r", extension_id, fields)
                continue
            found.setdefault(video.id, video)
        seen(len(found))
        cursor = page.next_cursor
        if cursor is None or len(found) >= MAX_VIDEOS:
            return list(found.values())[:MAX_VIDEOS]
    raise BadListing(f"source.list gave more than {MAX_PAGES} pages")


def save(db: sqlite3.Connection, source_id: str, videos: list[Video]) -> Changes:
    """Bring the media and movies of `source_id` in line with a complete listing, in one transaction.

    A video that is gone becomes `missing`. A movie a user corrected (`locked`) or a provider completed
    (`match`) keeps its details; its address and licence always follow the extension.
    """
    changes = Changes()
    now = datetime.now(UTC).isoformat()
    db.execute("BEGIN")
    try:
        known = {
            path: (status, rest)
            for path, status, *rest in db.execute(
                "SELECT m.path, m.status, m.url, m.license, m.author, v.title FROM media m "
                "LEFT JOIN movie v ON v.media_id = m.id WHERE m.source_id = ?",
                (source_id,),
            )
        }
        for video in videos:
            before = known.get(video.id)
            if before is None:
                changes.added += 1
            elif before != ("ok", [video.url, video.license, video.author, video.title]):
                changes.modified += 1
            (media_id,) = db.execute(
                "INSERT INTO media (source_id, path, size, status, added_at, recognized_path, url, license, author) "
                "VALUES (?, ?, 0, 'ok', ?, ?, ?, ?, ?) ON CONFLICT (source_id, path) DO UPDATE SET status = 'ok', "
                "url = excluded.url, license = excluded.license, author = excluded.author RETURNING id",
                (source_id, video.id, now, video.id, video.url, video.license, video.author),
            ).fetchone()
            db.execute(
                "INSERT INTO movie (media_id, title, sort_title, year, overview, runtime_ms, age_rating, rating, "
                "poster_image_id) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?) ON CONFLICT (media_id) DO UPDATE SET "
                "title = excluded.title, sort_title = excluded.sort_title, year = excluded.year, "
                "overview = excluded.overview, runtime_ms = excluded.runtime_ms, age_rating = excluded.age_rating, "
                "rating = excluded.rating, poster_image_id = excluded.poster_image_id "
                "WHERE locked = 0 AND match IS NULL",
                (
                    media_id, video.title, sort_title(video.title), video.year, video.synopsis, video.duration_ms,
                    video.age_rating, video.rating, images.link(db, video.poster),
                ),
            )  # fmt: skip
        listed = {video.id for video in videos}
        gone = [(source_id, path) for path, (status, _) in known.items() if status == "ok" and path not in listed]
        db.executemany("UPDATE media SET status = 'missing' WHERE source_id = ? AND path = ?", gone)
        changes.deleted = len(gone)
        db.execute("COMMIT")
    except BaseException:
        db.execute("ROLLBACK")
        raise
    return changes
