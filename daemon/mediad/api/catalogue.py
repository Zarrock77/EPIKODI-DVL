"""Catalogue routes (ADR 0003, sections 2 to 4): movies, series, seasons, episodes, files to review,
and what the active profile can continue watching.

Lists are paginated (`items`, `total`, `limit`, `offset`) and only hold files that are present
(`media.status = 'ok'`). Every playable item carries its `media_id` and the daemon URL that streams
it, so a client never builds a path or an id itself, and the `progress` of the active profile in it
(docs/daemon/progress.md). Images come the same way, as daemon URLs (`/images/{id}?size=thumb` in
lists, `size=large` for the detail screens), null when the item has none. An answer that holds TMDB
data carries the notice to show with it (`attribution`).

Every query that gives content holds a condition of `profiles/parental.py`: what the active profile may
not see is not listed, not counted, and a 404 by its id, as if it were not in the library (#454).
"""

import logging
import sqlite3
from collections.abc import Callable, Iterable
from pathlib import Path, PurePosixPath
from typing import Literal
from urllib.parse import quote

from fastapi import Depends, FastAPI, HTTPException, Query
from fastapi.responses import FileResponse
from pydantic import BaseModel

from ..library import images
from ..library.subtitles import describe
from ..library.tmdb import ATTRIBUTION
from ..profiles.parental import image_allowed, media_allowed, rating_allowed
from ..profiles.progress import LIBRARY_ID, Progress, as_progress, progress_of
from .profiles import active_profile_id

log = logging.getLogger("mediad.catalogue")

Limit = Query(50, ge=1, le=200)
Offset = Query(0, ge=0)
Order = Literal["asc", "desc"]
Sort = Literal["title", "year", "added_at"]


class Movie(BaseModel):
    id: int
    title: str
    year: int | None
    media_id: int
    stream_url: str
    added_at: str
    progress: Progress
    poster: str | None  # thumbnail


class CastMember(BaseModel):
    name: str
    character: str | None


class Metadata(BaseModel):
    """What TMDB gave (#99); every field is null until the item is enriched, or when TMDB has nothing."""

    overview: str | None
    age_rating: int | None  # 0, 10, 12, 16 or 18
    rating: float | None  # TMDB vote average, 0 to 10
    genres: list[str]
    cast: list[CastMember]  # main cast, in billing order
    match: Literal["auto", "none", "manual"] | None  # null: not asked yet
    attribution: str | None  # the TMDB notice to show next to this data; null when there is none
    poster_large: str | None
    backdrop: str | None  # large size


class MovieDetail(Movie, Metadata):
    runtime_ms: int | None


class MoviePage(BaseModel):
    items: list[Movie]
    total: int
    limit: int
    offset: int
    attribution: str | None  # the TMDB notice, set when an item of this page was found on TMDB


class Series(BaseModel):
    id: int
    title: str
    year: int | None
    season_count: int
    episode_count: int
    added_at: str  # of its newest present episode file
    poster: str | None  # thumbnail


class SeriesPage(BaseModel):
    items: list[Series]
    total: int
    limit: int
    offset: int
    attribution: str | None  # the TMDB notice, set when an item of this page was found on TMDB


class Season(BaseModel):
    id: int
    number: int  # 0 holds the specials
    title: str | None  # from TMDB
    overview: str | None
    episode_count: int
    poster: str | None  # thumbnail


class SeriesDetail(Metadata):
    id: int
    title: str
    year: int | None
    poster: str | None  # thumbnail
    seasons: list[Season]


class Episode(BaseModel):
    id: int
    number: int
    title: str | None
    overview: str | None  # from TMDB
    air_date: str | None  # YYYY-MM-DD, from TMDB
    media_id: int
    stream_url: str
    progress: Progress


class EpisodePage(BaseModel):
    items: list[Episode]
    total: int
    limit: int
    offset: int
    attribution: str | None  # set when an episode of this page carries TMDB data


class MediaFile(BaseModel):
    media_id: int
    path: str
    stream_url: str
    to_review: bool


class MediaPage(BaseModel):
    items: list[MediaFile]
    total: int
    limit: int
    offset: int


class ExternalSubtitle(BaseModel):
    """A subtitle file next to a video (#375), streamed by the daemon like the video itself."""

    id: int
    language: str | None  # the code written in the file name ("en", "fre"), lower case; null when none
    forced: bool  # only the lines spoken in another language than the audio
    hearing_impaired: bool  # the sounds are described too (SDH)
    format: Literal["srt", "vtt", "ass"]
    file_name: str  # for a client that has nothing better to show
    url: str  # the daemon route that streams the file, like `stream_url`


class ResumeItem(BaseModel):
    """A movie or an episode the active profile stopped in the middle of."""

    kind: Literal["movie", "episode"]
    id: int  # the movie id (GET /movies/{id}) or the episode id
    title: str  # the movie title, or the title of the series of the episode
    year: int | None  # of the movie or of the series
    series_id: int | None  # null for a movie
    season_number: int | None
    episode_number: int | None
    episode_title: str | None
    media_id: int
    stream_url: str
    progress: Progress  # its resume_position_ms is never null here
    updated_at: str  # last save, ISO 8601 UTC
    poster: str | None  # thumbnail; for an episode, the one of its series


class ResumePage(BaseModel):
    items: list[ResumeItem]
    total: int
    limit: int
    offset: int
    attribution: str | None  # the TMDB notice, set when an item of this page was found on TMDB


def stream_url(source_id: int | str, path: str) -> str:
    return f"/sources/{quote(str(source_id), safe='')}/stream?path={quote(path, safe='/')}"


def image_url(image_id: int | None, size: images.Size) -> str | None:
    return None if image_id is None else f"/images/{image_id}?size={size}"


def artwork_of(db: sqlite3.Connection, media_id: str | None) -> str | None:
    """The small poster of what plays: the film's, or the series' for an episode; None without one."""
    if media_id is None or not LIBRARY_ID.fullmatch(media_id):
        return None
    try:
        row = db.execute(
            "SELECT poster_image_id FROM movie WHERE media_id = ? UNION ALL "
            "SELECT s.poster_image_id FROM episode e JOIN season n ON n.id = e.season_id "
            "JOIN series s ON s.id = n.series_id WHERE e.media_id = ?",
            (int(media_id), int(media_id)),
        ).fetchone()
    except sqlite3.Error as exc:  # the playback state is never lost for an image
        log.warning("artwork of media %s not read: %s", media_id, exc)
        return None
    return None if row is None else image_url(row[0], "thumb")


def _notice(tmdb_ids: Iterable[int | None]) -> str | None:
    """The TMDB notice of an answer, when one of its items carries TMDB data."""
    return ATTRIBUTION if any(i is not None for i in tmdb_ids) else None


def _order_by(sort: str, order: str, columns: dict[str, str]) -> str:
    """Only names from `columns` reach the SQL: `sort` and `order` are validated Literals."""
    direction = "DESC" if order == "desc" else "ASC"
    return f"{columns[sort]} {direction}, id {direction}"


def add_catalogue_routes(app: FastAPI, db: sqlite3.Connection, any_token: Callable, image_folder: Path | None) -> None:
    # Every route is async, with nothing to await: `db` is one connection, used on the event loop thread only
    # (docs/daemon/database.md).
    read = {"dependencies": [Depends(any_token)], "tags": ["catalogue"]}
    shown_movies = (
        f"FROM movie v JOIN media m ON m.id = v.media_id WHERE m.status = 'ok' AND {rating_allowed('v.age_rating')}"
    )

    def page(select: str, count: str, params: tuple, order_by: str, limit: int, offset: int) -> tuple[list, int]:
        total = db.execute(count, params).fetchone()[0]
        rows = db.execute(f"{select} ORDER BY {order_by} LIMIT ? OFFSET ?", (*params, limit, offset)).fetchall()
        return rows, total

    @app.get("/movies", **read)
    async def list_movies(
        limit: int = Limit, offset: int = Offset, sort: Sort = "title", order: Order = "asc"
    ) -> MoviePage:
        rows, total = page(
            "SELECT * FROM (SELECT v.id, v.title, v.year, m.id AS media_id, m.source_id, m.path, m.added_at, "
            f"v.poster_image_id, v.tmdb_id, v.sort_title {shown_movies})",
            f"SELECT count(*) {shown_movies}",
            (),
            _order_by(sort, order, {"title": "sort_title", "year": "year", "added_at": "added_at"}),
            limit,
            offset,
        )
        progress = progress_of(db, [r[3] for r in rows])
        return {
            "items": [_movie(r, progress) for r in rows],
            "total": total,
            "limit": limit,
            "offset": offset,
            "attribution": _notice(r[8] for r in rows),
        }

    @app.get("/movies/{movie_id}", **read)
    async def get_movie(movie_id: int) -> MovieDetail:
        row = db.execute(
            "SELECT v.id, v.title, v.year, m.id, m.source_id, m.path, m.added_at, v.poster_image_id, v.runtime_ms, "
            f"v.overview, v.age_rating, v.rating, v.match, v.backdrop_image_id, v.tmdb_id {shown_movies} AND v.id = ?",
            (movie_id,),
        ).fetchone()
        if row is None:
            raise HTTPException(404, "no such movie")
        movie = _movie(row, progress_of(db, [row[3]]))
        return {**movie, "runtime_ms": row[8], **_metadata(db, "movie", movie_id, row[7], *row[9:])}

    # A series is listed while one of its episode files is present.
    series_select = (
        "SELECT * FROM (SELECT s.id, s.title, s.year, count(DISTINCT n.id) AS seasons, count(e.id) AS episodes, "
        "max(m.added_at) AS added_at, s.poster_image_id, s.tmdb_id, s.sort_title FROM series s "
        "JOIN season n ON n.series_id = s.id JOIN episode e ON e.season_id = n.id "
        "JOIN media m ON m.id = e.media_id AND m.status = 'ok' "
        f"WHERE {rating_allowed('s.age_rating')} GROUP BY s.id)"
    )

    @app.get("/series", **read)
    async def list_series(
        limit: int = Limit, offset: int = Offset, sort: Sort = "title", order: Order = "asc"
    ) -> SeriesPage:
        rows, total = page(
            series_select,
            f"SELECT count(*) FROM ({series_select})",
            (),
            _order_by(sort, order, {"title": "sort_title", "year": "year", "added_at": "added_at"}),
            limit,
            offset,
        )
        items = [
            {
                "id": i,
                "title": t,
                "year": y,
                "season_count": n,
                "episode_count": e,
                "added_at": a,
                "poster": image_url(p, "thumb"),
            }
            for i, t, y, n, e, a, p, _, _ in rows
        ]
        attribution = _notice(r[7] for r in rows)
        return {"items": items, "total": total, "limit": limit, "offset": offset, "attribution": attribution}

    @app.get("/series/{series_id}", **read)
    async def get_series(series_id: int) -> SeriesDetail:
        row = db.execute(
            f"SELECT s.id, s.title, s.year, s.poster_image_id, s.overview, s.age_rating, s.rating, s.match, "
            f"s.backdrop_image_id, s.tmdb_id FROM ({series_select}) "
            "JOIN series s USING (id) WHERE id = ?",
            (series_id,),
        ).fetchone()
        if row is None:
            raise HTTPException(404, "no such series")
        seasons = db.execute(
            "SELECT n.id, n.number, n.title, n.overview, count(e.id), n.poster_image_id FROM season n "
            "JOIN episode e ON e.season_id = n.id "
            "JOIN media m ON m.id = e.media_id AND m.status = 'ok' WHERE n.series_id = ? "
            "GROUP BY n.id ORDER BY n.number",
            (series_id,),
        ).fetchall()
        return {
            "id": row[0],
            "title": row[1],
            "year": row[2],
            "poster": image_url(row[3], "thumb"),
            "seasons": [
                {"id": i, "number": n, "title": t, "overview": o, "episode_count": c, "poster": image_url(p, "thumb")}
                for i, n, t, o, c, p in seasons
            ],
            **_metadata(db, "series", series_id, *row[3:]),
        }

    @app.get("/seasons/{season_id}/episodes", **read)
    async def list_episodes(
        season_id: int, limit: int = Limit, offset: int = Offset, order: Order = "asc"
    ) -> EpisodePage:
        present = db.execute(
            "SELECT 1 FROM episode e JOIN media m ON m.id = e.media_id AND m.status = 'ok' "
            "JOIN season n ON n.id = e.season_id JOIN series s ON s.id = n.series_id "
            f"WHERE e.season_id = ? AND {rating_allowed('s.age_rating')}",
            (season_id,),
        ).fetchone()
        # Like /series/{id}: a season whose files are all gone, or of a series above the rating, is not listed.
        if present is None:
            raise HTTPException(404, "no such season")
        rows, total = page(
            "SELECT * FROM (SELECT e.id, e.number, e.title, e.overview, e.air_date, e.tmdb_id, m.id AS media_id, "
            "m.source_id, m.path FROM episode e "
            "JOIN media m ON m.id = e.media_id WHERE e.season_id = ? AND m.status = 'ok')",
            "SELECT count(*) FROM episode e JOIN media m ON m.id = e.media_id "
            "WHERE e.season_id = ? AND m.status = 'ok'",
            (season_id,),
            _order_by("number", order, {"number": "number"}),
            limit,
            offset,
        )
        progress = progress_of(db, [mid for *_, mid, _, _ in rows])
        items = [
            {
                "id": i,
                "number": n,
                "title": t,
                "overview": o,
                "air_date": a,
                "media_id": mid,
                "stream_url": stream_url(src, p),
                "progress": progress.get(mid, Progress()),
            }
            for i, n, t, o, a, _, mid, src, p in rows
        ]
        attribution = _notice(tmdb_id for *_, tmdb_id, _, _, _ in rows)
        return {"items": items, "total": total, "limit": limit, "offset": offset, "attribution": attribution}

    @app.get(
        "/images/{image_id}",
        response_class=FileResponse,
        responses={200: {"content": {"image/*": {}}, "description": "The image file"}},
        **read,
    )
    async def get_image(image_id: int, size: images.Size) -> FileResponse:
        """One cached image; 404 when it was never downloaded or was evicted (the UI shows a placeholder)."""
        shown = db.execute(f"SELECT 1 FROM image i WHERE i.id = ? AND {image_allowed('i.id')}", (image_id,)).fetchone()
        path = images.file_for(db, image_folder, image_id, size) if image_folder and shown else None
        if path is None:
            raise HTTPException(404, "this image is not in the cache")
        # The content of an id never changes; private: the answer needs a token.
        return FileResponse(path, headers={"Cache-Control": "private, max-age=31536000, immutable"})

    @app.get("/media", **read)
    async def list_media(
        to_review: bool | None = None, limit: int = Limit, offset: int = Offset, order: Order = "asc"
    ) -> MediaPage:
        """The present files; `to_review=true` keeps the ones no recognition rule knew (#104)."""
        where = f"status = 'ok' AND {media_allowed('media.id')}" + ("" if to_review is None else " AND to_review = ?")
        params = () if to_review is None else (int(to_review),)
        rows, total = page(
            f"SELECT id, source_id, path, to_review FROM media WHERE {where}",
            f"SELECT count(*) FROM media WHERE {where}",
            params,
            _order_by("path", order, {"path": "path"}),
            limit,
            offset,
        )
        items = [
            {"media_id": i, "path": p, "stream_url": stream_url(src, p), "to_review": bool(r)} for i, src, p, r in rows
        ]
        return {"items": items, "total": total, "limit": limit, "offset": offset}

    @app.get("/media/{media_id}/subtitles", **read)
    async def list_subtitles(media_id: int) -> list[ExternalSubtitle]:
        """The subtitle files next to a present video, by language (none last), then by file name."""
        video = db.execute(
            f"SELECT source_id, path FROM media WHERE id = ? AND status = 'ok' AND {media_allowed('media.id')}",
            (media_id,),
        ).fetchone()
        if video is None:
            raise HTTPException(404, "unknown media")
        source_id, video_path = video
        found = []
        for row_id, path in db.execute("SELECT id, path FROM subtitle WHERE media_id = ?", (media_id,)):
            about = describe(path, video_path)
            found.append(
                {
                    "id": row_id,
                    **vars(about),
                    "file_name": PurePosixPath(path).name,
                    "url": stream_url(source_id, path),
                }
            )
        return sorted(found, key=lambda s: (s["language"] is None, s["language"] or "", s["file_name"]))

    # The present movies and episodes the active profile has a resume point in. A file to review has
    # no catalogue row, so it is not listed.
    resume_select = (
        "SELECT * FROM (SELECT v.id AS movie_id, e.id AS episode_id, coalesce(v.title, s.title) AS title, "
        "coalesce(v.year, s.year) AS year, s.id AS series_id, n.number AS season_number, "
        "e.number AS episode_number, e.title AS episode_title, m.id AS media_id, m.source_id, m.path, "
        "p.position_ms, p.duration_ms, p.watched, p.updated_at, "
        "coalesce(v.poster_image_id, s.poster_image_id) AS poster_image_id, "
        "coalesce(v.tmdb_id, s.tmdb_id, e.tmdb_id) AS tmdb_id FROM progress p "
        "JOIN media m ON m.id = p.media_id AND m.status = 'ok' "
        "LEFT JOIN movie v ON v.media_id = m.id LEFT JOIN episode e ON e.media_id = m.id "
        "LEFT JOIN season n ON n.id = e.season_id LEFT JOIN series s ON s.id = n.series_id "
        "WHERE p.profile_id = ? AND p.position_ms > 0 AND (v.id IS NOT NULL OR e.id IS NOT NULL) "
        f"AND {media_allowed('m.id')})"
    )

    @app.get("/continue-watching", **read)
    async def continue_watching(limit: int = Limit, offset: int = Offset) -> ResumePage:
        """What the active profile stopped in the middle of, last saved first; `409` without an active profile."""
        rows, total = page(
            resume_select,
            f"SELECT count(*) FROM ({resume_select})",
            (active_profile_id(db),),
            "updated_at DESC, media_id DESC",
            limit,
            offset,
        )
        return {
            "items": [_resume_item(r) for r in rows],
            "total": total,
            "limit": limit,
            "offset": offset,
            "attribution": _notice(r[-1] for r in rows),
        }


def _movie(row: tuple, progress: dict[int, Progress]) -> dict:
    movie_id, title, year, media_id, source_id, path, added_at, poster, *_ = row
    return {
        "id": movie_id,
        "title": title,
        "year": year,
        "media_id": media_id,
        "stream_url": stream_url(source_id, path),
        "added_at": added_at,
        "progress": progress.get(media_id, Progress()),
        "poster": image_url(poster, "thumb"),
    }


def _resume_item(row: tuple) -> dict:
    movie_id, episode_id, title, year, series_id, season_number, episode_number, episode_title, *file = row
    media_id, source_id, path, position_ms, duration_ms, watched, updated_at, poster, _ = file
    return {
        "kind": "movie" if movie_id is not None else "episode",
        "id": movie_id if movie_id is not None else episode_id,
        "title": title,
        "year": year,
        "series_id": series_id,
        "season_number": season_number,
        "episode_number": episode_number,
        "episode_title": episode_title,
        "media_id": media_id,
        "stream_url": stream_url(source_id, path),
        "progress": as_progress(position_ms, duration_ms, watched),
        "updated_at": updated_at,
        "poster": image_url(poster, "thumb"),
    }


def _metadata(db: sqlite3.Connection, kind: Literal["movie", "series"], item_id: int, *row) -> dict:
    """The Metadata fields of a movie or a series; `row` is (poster, overview, age_rating, rating, match, backdrop,
    tmdb_id)."""
    poster, overview, age_rating, rating, match, backdrop, tmdb_id = row
    # `kind` is a Literal, so only "movie_genre", "series_cast"... reach the SQL.
    genres = db.execute(
        f"SELECT g.name FROM {kind}_genre j JOIN genre g ON g.id = j.genre_id WHERE j.{kind}_id = ? ORDER BY g.name",
        (item_id,),
    ).fetchall()
    cast = db.execute(
        f"SELECT name, character FROM {kind}_cast WHERE {kind}_id = ? ORDER BY position", (item_id,)
    ).fetchall()
    return {
        "overview": overview,
        "age_rating": age_rating,
        "rating": rating,
        "genres": [name for (name,) in genres],
        "cast": [{"name": name, "character": character} for name, character in cast],
        "match": match,
        # TMDB data stays shown after a rename (match back to NULL): so does its notice
        "attribution": _notice([tmdb_id]),
        "poster_large": image_url(poster, "large"),
        "backdrop": image_url(backdrop, "large"),
    }
