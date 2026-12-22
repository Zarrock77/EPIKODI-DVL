"""Enrichment: the details of the movies and series of a source (#99), docs/daemon/enrichment.md.

It runs after an index run, never inside a request. TMDB is asked from a worker thread, one call
after the other and once per distinct title; the answers are written on the event loop thread in one
short transaction per item, like the index (the database is only used from that thread). A title TMDB
does not know is then asked to the metadata extensions (`extension_metadata.find`, #465).

Images are linked as `image` rows; `images.download` fetches their files after the run.

An item is asked while its `match` is NULL: a new file, or a file whose recognised title changed.
`auto` (found) and `none` (not found) are not asked again. A `locked` row is never written.

shortcut: `none` is not retried on its own (a title TMDB adds later stays unknown until a rename, a user
correction (#104) or a metadata extension that starts for the first time).
"""

import asyncio
import logging
import sqlite3
from collections.abc import Awaitable, Callable
from contextlib import contextmanager
from typing import Literal, Protocol

from .images import link
from .tmdb import Details, SeasonInfo, Tmdb, TmdbUnavailable, image_url

log = logging.getLogger("mediad.enrich")

# (kind, title, year): the details a metadata extension gives, None when no one knows the title.
AskExtensions = Callable[[Literal["movie", "series"], str, int | None], Awaitable[Details | None]]


class Progress(Protocol):
    matched: int  # items found in this run, on TMDB or by an extension
    not_found: int
    left: int  # lookups still to do


@contextmanager
def _transaction(db: sqlite3.Connection):
    db.execute("BEGIN")
    try:
        yield
        db.execute("COMMIT")
    except BaseException:
        db.execute("ROLLBACK")
        raise


def pending_movies(db: sqlite3.Connection, source_id: str) -> dict[tuple, list[int]]:
    """The movies to ask, grouped by (title, year): one lookup per distinct title."""
    groups: dict[tuple, list[int]] = {}
    for movie_id, title, year in db.execute(
        "SELECT v.id, v.title, v.year FROM movie v JOIN media m ON m.id = v.media_id "
        "WHERE m.source_id = ? AND m.status = 'ok' AND v.match IS NULL AND v.locked = 0 ORDER BY v.id",
        (source_id,),
    ):
        groups.setdefault((title, year), []).append(movie_id)
    return groups


def pending_series(db: sqlite3.Connection, source_id: str) -> list[tuple[int, str, int | None]]:
    return db.execute(
        "SELECT DISTINCT s.id, s.title, s.year FROM series s JOIN season n ON n.series_id = s.id "
        "JOIN episode e ON e.season_id = n.id JOIN media m ON m.id = e.media_id "
        "WHERE m.source_id = ? AND m.status = 'ok' AND s.match IS NULL AND s.locked = 0 ORDER BY s.id",
        (source_id,),
    ).fetchall()


def pending_seasons(db: sqlite3.Connection, source_id: str) -> list[tuple[int, int, int]]:
    """(season id, series TMDB id, season number) of the matched series, not asked yet."""
    return db.execute(
        "SELECT DISTINCT n.id, s.tmdb_id, n.number FROM season n JOIN series s ON s.id = n.series_id "
        "JOIN episode e ON e.season_id = n.id JOIN media m ON m.id = e.media_id "
        "WHERE m.source_id = ? AND m.status = 'ok' AND n.match IS NULL AND s.match = 'auto' "
        "AND s.tmdb_id IS NOT NULL ORDER BY n.id",
        (source_id,),
    ).fetchall()


def count_pending(db: sqlite3.Connection, source_id: str) -> int:
    return len(pending_movies(db, source_id)) + len(pending_series(db, source_id)) + len(pending_seasons(db, source_id))


async def _ask(call, *args):
    """`call` in a worker thread; an answer that misses an expected field counts as TMDB being unavailable."""
    try:
        return await asyncio.to_thread(call, *args)
    except (KeyError, TypeError, AttributeError, ValueError) as exc:
        raise TmdbUnavailable(f"TMDB answered something unexpected ({type(exc).__name__})") from None


async def enrich_source(
    db: sqlite3.Connection, source_id: str, api: Tmdb | None, ask_extensions: AskExtensions, progress: Progress
) -> None:
    """Ask TMDB for what is pending in `source_id`, then the extensions for a title it does not know.

    TmdbUnavailable stops the run (the rest waits). Without TMDB (`api` None: no token) only the
    extensions are asked, and what they do not know stays pending: TMDB may know it, once there is a token.
    """
    movies = pending_movies(db, source_id)
    series = pending_series(db, source_id)
    progress.left = len(movies) + len(series) + len(pending_seasons(db, source_id))
    for (title, year), ids in movies.items():
        details = await _ask(api.movie, title, year) if api else None
        details = details or await ask_extensions("movie", title, year)
        if details is None and api is None:
            continue
        with _transaction(db):
            _save_movies(db, ids, title, year, details)
        _count(progress, details)
    for series_id, title, year in series:
        details = await _ask(api.series, title, year) if api else None
        details = details or await ask_extensions("series", title, year)
        if details is None and api is None:
            continue
        with _transaction(db):
            _save_series(db, series_id, details)
        _count(progress, details)
    if api is None:
        return
    seasons = pending_seasons(db, source_id)  # the series matched above have seasons to ask now
    progress.left = len(seasons)
    for season_id, tmdb_id, number in seasons:
        info = await _ask(api.season, tmdb_id, number)
        with _transaction(db):
            _save_season(db, season_id, info)
        _count(progress, info)


def _count(progress: Progress, found: object) -> None:
    progress.left -= 1
    if found is None:
        progress.not_found += 1
    else:
        progress.matched += 1


def _genre_ids(db: sqlite3.Connection, names: list[str]) -> list[int]:
    ids = []
    for name in dict.fromkeys(names):  # once each, in order
        db.execute("INSERT OR IGNORE INTO genre (name) VALUES (?)", (name,))
        ids.append(db.execute("SELECT id FROM genre WHERE name = ?", (name,)).fetchone()[0])
    return ids


def _save_movies(db: sqlite3.Connection, ids: list[int], title: str, year: int | None, details: Details | None) -> None:
    """Only rows still pending under the title that was asked: a rename during the call wins."""
    d = details or Details(tmdb_id=None)
    for movie_id in ids:
        updated = db.execute(
            "UPDATE movie SET overview = ?, runtime_ms = ?, age_rating = ?, rating = ?, tmdb_id = ?, "
            "metadata_extension = ?, attribution = ?, poster_image_id = ?, backdrop_image_id = ?, match = ? "
            "WHERE id = ? AND locked = 0 AND match IS NULL AND title = ? AND year IS ?",
            (
                d.overview,
                d.runtime_ms,
                d.age_rating,
                d.rating,
                d.tmdb_id,
                d.extension_id,
                d.attribution,
                link(db, d.poster_url or image_url(d.poster_path)),
                link(db, image_url(d.backdrop_path)),
                "auto" if details else "none",
                movie_id,
                title,
                year,
            ),
        ).rowcount
        if not updated:  # locked, renamed or gone meanwhile
            continue
        db.execute("DELETE FROM movie_genre WHERE movie_id = ?", (movie_id,))
        db.executemany(
            "INSERT INTO movie_genre (movie_id, genre_id) VALUES (?, ?)",
            [(movie_id, g) for g in _genre_ids(db, d.genres)],
        )
        db.execute("DELETE FROM movie_cast WHERE movie_id = ?", (movie_id,))
        db.executemany(
            "INSERT INTO movie_cast (movie_id, position, name, character) VALUES (?, ?, ?, ?)",
            [(movie_id, i, name, character) for i, (name, character) in enumerate(d.cast)],
        )


def _save_series(db: sqlite3.Connection, series_id: int, details: Details | None) -> None:
    d = details or Details(tmdb_id=None)
    updated = db.execute(
        "UPDATE series SET overview = ?, age_rating = ?, rating = ?, tmdb_id = ?, metadata_extension = ?, "
        "attribution = ?, poster_image_id = ?, backdrop_image_id = ?, match = ? "
        "WHERE id = ? AND locked = 0 AND match IS NULL",
        (
            d.overview,
            d.age_rating,
            d.rating,
            d.tmdb_id,
            d.extension_id,
            d.attribution,
            link(db, d.poster_url or image_url(d.poster_path)),
            link(db, image_url(d.backdrop_path)),
            "auto" if details else "none",
            series_id,
        ),
    ).rowcount
    if not updated:
        return
    db.execute("DELETE FROM series_genre WHERE series_id = ?", (series_id,))
    db.executemany(
        "INSERT INTO series_genre (series_id, genre_id) VALUES (?, ?)",
        [(series_id, g) for g in _genre_ids(db, d.genres)],
    )
    db.execute("DELETE FROM series_cast WHERE series_id = ?", (series_id,))
    db.executemany(
        "INSERT INTO series_cast (series_id, position, name, character) VALUES (?, ?, ?, ?)",
        [(series_id, i, name, character) for i, (name, character) in enumerate(d.cast)],
    )


def _save_season(db: sqlite3.Connection, season_id: int, info: SeasonInfo | None) -> None:
    """The season and the episodes TMDB knows; an episode it does not know keeps its file name data."""
    if info is None:
        db.execute("UPDATE season SET match = 'none' WHERE id = ?", (season_id,))
        return
    db.execute(
        "UPDATE season SET title = ?, overview = ?, poster_image_id = ?, match = 'auto' WHERE id = ?",
        (info.title, info.overview, link(db, image_url(info.poster_path)), season_id),
    )
    for episode_id, number in db.execute(
        "SELECT id, number FROM episode WHERE season_id = ? AND locked = 0", (season_id,)
    ).fetchall():
        found = info.episodes.get(number)
        if found is not None:
            db.execute(
                "UPDATE episode SET title = coalesce(?, title), overview = ?, air_date = ?, tmdb_id = ? WHERE id = ?",
                (found.title, found.overview, found.air_date, found.tmdb_id, episode_id),
            )
