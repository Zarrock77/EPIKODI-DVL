"""Enrichment: the details of the movies and series of a source (#99), docs/daemon/enrichment.md.

It runs after an index run and when the daily check of `api/app.py` finds work, never inside a
request. TMDB is asked from a worker thread, one call after the other and once per distinct title;
the answers are written on the event loop thread in one short transaction per item, like the index
(the database is only used from that thread). A title TMDB does not know is then asked to the metadata
extensions (`extension_metadata.find`, #465).

Images are linked as `image` rows; `images.download` fetches their files after the run.

An item is searched while its `match` is NULL: a new file, or a file whose recognised title changed.
`auto` (found) and `none` (not found) are not searched again. A `locked` row (a user correction, #104)
is never searched nor given another TMDB id.

TMDB data is kept 6 months at most (ADR 0011): each row stores when it was fetched (`fetched_at`).
A found item fetched before `freshness.REFRESH_AFTER` is refreshed by its TMDB id (one call, no
search), a locked one too: only its TMDB details change, never its title, year or id. `expire`
deletes what could not be refreshed in time. The details an extension gave are not TMDB's: they have
no date, and stay.

shortcut: `none` is not searched again before it expires, 6 months later (a title TMDB adds meanwhile
stays unknown until then, a rename, a user correction (#104) or a metadata extension that starts for
the first time).
"""

import asyncio
import logging
import sqlite3
from collections.abc import Awaitable, Callable
from contextlib import contextmanager
from typing import Literal, Protocol

from .images import link
from .recognize import recognize
from .tmdb import IMAGES, Details, SeasonInfo, Tmdb, TmdbUnavailable, image_url

log = logging.getLogger("mediad.enrich")

Kind = Literal["movie", "series"]
# (kind, title, year): the details a metadata extension gives, None when no one knows the title.
AskExtensions = Callable[[Kind, str, int | None], Awaitable[Details | None]]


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
    """The movies to search, grouped by (title, year): one lookup per distinct title."""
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


def stale_movies(db: sqlite3.Connection, source_id: str, before: str) -> dict[int, list[int]]:
    """The found movies whose details were fetched before `before` (or deleted), by TMDB id: one call each."""
    groups: dict[int, list[int]] = {}
    for movie_id, tmdb_id in db.execute(
        "SELECT v.id, v.tmdb_id FROM movie v JOIN media m ON m.id = v.media_id "
        "WHERE m.source_id = ? AND m.status = 'ok' AND v.match IN ('auto', 'manual') AND v.tmdb_id IS NOT NULL "
        "AND (v.fetched_at IS NULL OR v.fetched_at < ?) ORDER BY v.id",
        (source_id, before),
    ):
        groups.setdefault(tmdb_id, []).append(movie_id)
    return groups


def stale_series(db: sqlite3.Connection, source_id: str, before: str) -> list[tuple[int, int]]:
    """(series id, TMDB id) of the found series whose details were fetched before `before` (or deleted)."""
    return db.execute(
        "SELECT DISTINCT s.id, s.tmdb_id FROM series s JOIN season n ON n.series_id = s.id "
        "JOIN episode e ON e.season_id = n.id JOIN media m ON m.id = e.media_id "
        "WHERE m.source_id = ? AND m.status = 'ok' AND s.match IN ('auto', 'manual') AND s.tmdb_id IS NOT NULL "
        "AND (s.fetched_at IS NULL OR s.fetched_at < ?) ORDER BY s.id",
        (source_id, before),
    ).fetchall()


def pending_seasons(db: sqlite3.Connection, source_id: str, before: str = "") -> list[tuple[int, int, int]]:
    """(season id, series TMDB id, season number) of the matched series: not asked yet, or found before `before`."""
    return db.execute(
        "SELECT DISTINCT n.id, s.tmdb_id, n.number FROM season n JOIN series s ON s.id = n.series_id "
        "JOIN episode e ON e.season_id = n.id JOIN media m ON m.id = e.media_id "
        "WHERE m.source_id = ? AND m.status = 'ok' AND (n.match IS NULL OR (n.match = 'auto' AND n.fetched_at < ?)) "
        "AND s.match = 'auto' AND s.tmdb_id IS NOT NULL ORDER BY n.id",
        (source_id, before),
    ).fetchall()


def count_pending(db: sqlite3.Connection, source_id: str, before: str = "") -> int:
    """The lookups to do: what was never asked or was deleted, and what was fetched before `before`."""
    return (
        len(pending_movies(db, source_id))
        + len(pending_series(db, source_id))
        + len(stale_movies(db, source_id, before))
        + len(stale_series(db, source_id, before))
        + len(pending_seasons(db, source_id, before))
    )


def count_stale_images(db: sqlite3.Connection, source_id: str, before: str) -> int:
    """The TMDB images of the movies, series and seasons of `source_id` that `images.download` fetches again:
    downloaded before `before`, or emptied by `images.expire`. They are not lookups: `left` leaves them out."""
    return db.execute(
        "SELECT count(*) FROM image i WHERE i.url LIKE ? AND (i.fetched_at IS NULL OR i.fetched_at < ?) AND ("
        "EXISTS (SELECT 1 FROM movie v JOIN media m ON m.id = v.media_id WHERE m.source_id = ? AND m.status = 'ok' "
        "AND i.id IN (v.poster_image_id, v.backdrop_image_id)) OR "
        "EXISTS (SELECT 1 FROM season n JOIN series s ON s.id = n.series_id JOIN episode e ON e.season_id = n.id "
        "JOIN media m ON m.id = e.media_id WHERE m.source_id = ? AND m.status = 'ok' "
        "AND i.id IN (s.poster_image_id, s.backdrop_image_id, n.poster_image_id)))",
        (IMAGES + "%", before, source_id, source_id),
    ).fetchone()[0]


async def _ask(call, *args):
    """`call` in a worker thread; an answer that misses an expected field counts as TMDB being unavailable."""
    try:
        return await asyncio.to_thread(call, *args)
    except (KeyError, TypeError, AttributeError, ValueError) as exc:
        raise TmdbUnavailable(f"TMDB answered something unexpected ({type(exc).__name__})") from None


async def enrich_source(
    db: sqlite3.Connection,
    source_id: str,
    api: Tmdb | None,
    ask_extensions: AskExtensions,
    progress: Progress,
    fetched_at: str,
    refresh_before: str,
) -> None:
    """Ask TMDB for what is pending in `source_id`, then the extensions for a title it does not know, and
    TMDB again for what it gave before `refresh_before`.

    What comes from TMDB is dated `fetched_at`. TmdbUnavailable stops the run (the rest waits). Without
    TMDB (`api` None: no token) only the extensions are asked, and what they do not know stays pending:
    TMDB may know it, once there is a token.
    """
    movies = pending_movies(db, source_id)
    series = pending_series(db, source_id)
    old_movies = stale_movies(db, source_id, refresh_before)
    old_series = stale_series(db, source_id, refresh_before)
    seasons = pending_seasons(db, source_id, refresh_before)
    progress.left = len(movies) + len(series) + len(old_movies) + len(old_series) + len(seasons)
    for (title, year), ids in movies.items():
        details = await _ask(api.movie, title, year) if api else None
        details = details or await ask_extensions("movie", title, year)
        if details is None and api is None:
            continue
        with _transaction(db):
            _save_movies(db, ids, title, year, details, fetched_at)
        _count(progress, details)
    for series_id, title, year in series:
        details = await _ask(api.series, title, year) if api else None
        details = details or await ask_extensions("series", title, year)
        if details is None and api is None:
            continue
        with _transaction(db):
            _save_series(db, series_id, details, fetched_at)
        _count(progress, details)
    if api is None:
        return
    for tmdb_id, ids in old_movies.items():
        details = await _ask(api.movie_details, tmdb_id)
        if details is not None:  # gone from TMDB: the data stays until it expires
            with _transaction(db):
                for movie_id in ids:
                    _refresh(db, "movie", movie_id, tmdb_id, details, fetched_at, refresh_before)
        _count(progress, details)
    for series_id, tmdb_id in old_series:
        details = await _ask(api.series_details, tmdb_id)
        if details is not None:
            with _transaction(db):
                _refresh(db, "series", series_id, tmdb_id, details, fetched_at, refresh_before)
        _count(progress, details)
    seasons = pending_seasons(db, source_id, refresh_before)  # the series matched above have seasons to ask now
    progress.left = len(seasons)
    for season_id, tmdb_id, number in seasons:
        info = await _ask(api.season, tmdb_id, number)
        with _transaction(db):
            _save_season(db, season_id, info, fetched_at)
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


def _set_lists(db: sqlite3.Connection, kind: Kind, item_id: int, d: Details) -> None:
    """The genres and the main cast of one row become those of `d`. `kind` is a Literal: safe in the SQL."""
    db.execute(f"DELETE FROM {kind}_genre WHERE {kind}_id = ?", (item_id,))
    db.executemany(
        f"INSERT INTO {kind}_genre ({kind}_id, genre_id) VALUES (?, ?)",
        [(item_id, g) for g in _genre_ids(db, d.genres)],
    )
    db.execute(f"DELETE FROM {kind}_cast WHERE {kind}_id = ?", (item_id,))
    db.executemany(
        f"INSERT INTO {kind}_cast ({kind}_id, position, name, character) VALUES (?, ?, ?, ?)",
        [(item_id, i, name, character) for i, (name, character) in enumerate(d.cast)],
    )


def _date(d: Details, fetched_at: str) -> str | None:
    """The `fetched_at` of a searched row: none for the details of an extension, which `expire` must not delete."""
    return None if d.extension_id else fetched_at


def _save_movies(
    db: sqlite3.Connection, ids: list[int], title: str, year: int | None, details: Details | None, fetched_at: str
) -> None:
    """Only rows still pending under the title that was asked: a rename during the call wins."""
    d = details or Details(tmdb_id=None)
    for movie_id in ids:
        updated = db.execute(
            "UPDATE movie SET overview = ?, runtime_ms = ?, age_rating = ?, rating = ?, tmdb_id = ?, "
            "metadata_extension = ?, attribution = ?, poster_image_id = ?, backdrop_image_id = ?, match = ?, "
            "fetched_at = ? "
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
                _date(d, fetched_at),
                movie_id,
                title,
                year,
            ),
        ).rowcount
        if updated:  # else locked, renamed or gone meanwhile
            _set_lists(db, "movie", movie_id, d)


def _save_series(db: sqlite3.Connection, series_id: int, details: Details | None, fetched_at: str) -> None:
    d = details or Details(tmdb_id=None)
    updated = db.execute(
        "UPDATE series SET overview = ?, age_rating = ?, rating = ?, tmdb_id = ?, metadata_extension = ?, "
        "attribution = ?, poster_image_id = ?, backdrop_image_id = ?, match = ?, fetched_at = ? "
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
            _date(d, fetched_at),
            series_id,
        ),
    ).rowcount
    if updated:
        _set_lists(db, "series", series_id, d)


def _refresh(
    db: sqlite3.Connection, kind: Kind, item_id: int, tmdb_id: int, d: Details, fetched_at: str, before: str
) -> None:
    """New TMDB details for a found row, asked by its TMDB id. Its title, year, id and match stay, so a
    correction stays too; a row renamed, corrected or refreshed during the call is left as it is."""
    runtime = "runtime_ms = ?, " if kind == "movie" else ""
    updated = db.execute(
        f"UPDATE {kind} SET overview = ?, {runtime}age_rating = ?, rating = ?, poster_image_id = ?, "
        "backdrop_image_id = ?, fetched_at = ? WHERE id = ? AND tmdb_id = ? AND match IN ('auto', 'manual') "
        "AND (fetched_at IS NULL OR fetched_at < ?)",
        (
            d.overview,
            *((d.runtime_ms,) if kind == "movie" else ()),
            d.age_rating,
            d.rating,
            link(db, image_url(d.poster_path)),
            link(db, image_url(d.backdrop_path)),
            fetched_at,
            item_id,
            tmdb_id,
            before,
        ),
    ).rowcount
    if updated:
        _set_lists(db, kind, item_id, d)


def _forget_episodes(db: sqlite3.Connection, season_id: int, keep: set[int]) -> None:
    """The episodes of a season but `keep` lose their TMDB details; unlocked ones take back the title of
    their file name, which the TMDB title replaced."""
    for episode_id, path in db.execute(
        "SELECT e.id, m.path FROM episode e JOIN media m ON m.id = e.media_id "
        "WHERE e.season_id = ? AND e.tmdb_id IS NOT NULL",
        (season_id,),
    ).fetchall():
        if episode_id not in keep:
            db.execute(
                "UPDATE episode SET title = CASE WHEN locked = 1 THEN title ELSE ? END, overview = NULL, "
                "air_date = NULL, tmdb_id = NULL WHERE id = ?",
                (recognize(path).episode_title, episode_id),
            )


def _save_season(db: sqlite3.Connection, season_id: int, info: SeasonInfo | None, fetched_at: str) -> None:
    """The season and the episodes TMDB knows; an episode it does not know keeps its file name data, and
    loses what an earlier answer gave it. A locked episode is never written by an answer."""
    keep = {row[0] for row in db.execute("SELECT id FROM episode WHERE season_id = ? AND locked = 1", (season_id,))}
    if info is None:
        db.execute(
            "UPDATE season SET title = NULL, overview = NULL, poster_image_id = NULL, match = 'none', "
            "fetched_at = ? WHERE id = ?",
            (fetched_at, season_id),
        )
        _forget_episodes(db, season_id, keep)
        return
    db.execute(
        "UPDATE season SET title = ?, overview = ?, poster_image_id = ?, match = 'auto', fetched_at = ? WHERE id = ?",
        (info.title, info.overview, link(db, image_url(info.poster_path)), fetched_at, season_id),
    )
    for episode_id, number in db.execute(
        "SELECT id, number FROM episode WHERE season_id = ? AND locked = 0", (season_id,)
    ).fetchall():
        episode = info.episodes.get(number)
        if episode is not None:
            keep.add(episode_id)
            db.execute(
                "UPDATE episode SET title = coalesce(?, title), overview = ?, air_date = ?, tmdb_id = ? WHERE id = ?",
                (episode.title, episode.overview, episode.air_date, episode.tmdb_id, episode_id),
            )
    _forget_episodes(db, season_id, keep)


def expire(db: sqlite3.Connection, before: str) -> int:
    """Delete the TMDB data fetched before `before` (ADR 0011); the number of rows it was taken from.

    An unlocked movie or series goes back to "not asked", so the next run searches it again; a
    correction (locked) keeps its title, year and TMDB id, and the next run refreshes it by that id.
    Episodes take back the title of their file name. Genres nothing uses any more go too. The image
    files go with `images.expire`.
    """
    with _transaction(db):
        cleared = 0
        for kind in ("movie", "series"):
            ids = [row[0] for row in db.execute(f"SELECT id FROM {kind} WHERE fetched_at < ?", (before,))]
            runtime = "runtime_ms = NULL, " if kind == "movie" else ""
            for item_id in ids:
                _set_lists(db, kind, item_id, Details(tmdb_id=0))
                db.execute(
                    f"UPDATE {kind} SET overview = NULL, {runtime}age_rating = NULL, rating = NULL, "
                    "poster_image_id = NULL, backdrop_image_id = NULL, fetched_at = NULL, "
                    "tmdb_id = CASE WHEN locked = 1 THEN tmdb_id END, match = CASE WHEN locked = 1 THEN match END "
                    "WHERE id = ?",
                    (item_id,),
                )
            cleared += len(ids)
        seasons = [row[0] for row in db.execute("SELECT id FROM season WHERE fetched_at < ?", (before,))]
        for season_id in seasons:
            db.execute(
                "UPDATE season SET title = NULL, overview = NULL, poster_image_id = NULL, match = NULL, "
                "fetched_at = NULL WHERE id = ?",
                (season_id,),
            )
            _forget_episodes(db, season_id, keep=set())
        cleared += len(seasons)
        if cleared:  # the genre names came from TMDB too, unless an album still uses them
            db.execute(
                "DELETE FROM genre WHERE id NOT IN (SELECT genre_id FROM movie_genre UNION "
                "SELECT genre_id FROM series_genre UNION SELECT genre_id FROM album_genre)"
            )
    return cleared
