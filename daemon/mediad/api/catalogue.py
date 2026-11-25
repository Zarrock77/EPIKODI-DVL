"""Catalogue routes (ADR 0003, sections 2 to 4): movies, series, seasons, episodes, files to review.

Lists are paginated (`items`, `total`, `limit`, `offset`) and only hold files that are present
(`media.status = 'ok'`). Every playable item carries its `media_id` and the daemon URL that streams
it, so a client never builds a path or an id itself.
"""

import sqlite3
from collections.abc import Callable
from typing import Literal
from urllib.parse import quote

from fastapi import Depends, FastAPI, HTTPException, Query
from pydantic import BaseModel

from ..library.tmdb import ATTRIBUTION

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


class MovieDetail(Movie, Metadata):
    runtime_ms: int | None


class MoviePage(BaseModel):
    items: list[Movie]
    total: int
    limit: int
    offset: int


class Series(BaseModel):
    id: int
    title: str
    year: int | None
    season_count: int
    episode_count: int


class SeriesPage(BaseModel):
    items: list[Series]
    total: int
    limit: int
    offset: int


class Season(BaseModel):
    id: int
    number: int  # 0 holds the specials
    title: str | None  # from TMDB
    overview: str | None
    episode_count: int


class SeriesDetail(Metadata):
    id: int
    title: str
    year: int | None
    seasons: list[Season]


class Episode(BaseModel):
    id: int
    number: int
    title: str | None
    overview: str | None  # from TMDB
    air_date: str | None  # YYYY-MM-DD, from TMDB
    media_id: int
    stream_url: str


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


def stream_url(source_id: int | str, path: str) -> str:
    return f"/sources/{quote(str(source_id), safe='')}/stream?path={quote(path, safe='/')}"


def _order_by(sort: str, order: str, columns: dict[str, str]) -> str:
    """Only names from `columns` reach the SQL: `sort` and `order` are validated Literals."""
    direction = "DESC" if order == "desc" else "ASC"
    return f"{columns[sort]} {direction}, id {direction}"


def add_catalogue_routes(app: FastAPI, db: sqlite3.Connection, any_token: Callable) -> None:
    read = {"dependencies": [Depends(any_token)], "tags": ["catalogue"]}

    def page(select: str, count: str, params: tuple, order_by: str, limit: int, offset: int) -> tuple[list, int]:
        total = db.execute(count, params).fetchone()[0]
        rows = db.execute(f"{select} ORDER BY {order_by} LIMIT ? OFFSET ?", (*params, limit, offset)).fetchall()
        return rows, total

    @app.get("/movies", **read)
    def list_movies(limit: int = Limit, offset: int = Offset, sort: Sort = "title", order: Order = "asc") -> MoviePage:
        rows, total = page(
            "SELECT * FROM (SELECT v.id, v.title, v.year, m.id AS media_id, m.source_id, m.path, m.added_at, "
            "v.sort_title FROM movie v JOIN media m ON m.id = v.media_id WHERE m.status = 'ok')",
            "SELECT count(*) FROM movie v JOIN media m ON m.id = v.media_id WHERE m.status = 'ok'",
            (),
            _order_by(sort, order, {"title": "sort_title", "year": "year", "added_at": "added_at"}),
            limit,
            offset,
        )
        return {"items": [_movie(r) for r in rows], "total": total, "limit": limit, "offset": offset}

    @app.get("/movies/{movie_id}", **read)
    def get_movie(movie_id: int) -> MovieDetail:
        row = db.execute(
            "SELECT v.id, v.title, v.year, m.id, m.source_id, m.path, m.added_at, v.runtime_ms, v.overview, "
            "v.age_rating, v.rating, v.match, v.tmdb_id FROM movie v "
            "JOIN media m ON m.id = v.media_id WHERE v.id = ? AND m.status = 'ok'",
            (movie_id,),
        ).fetchone()
        if row is None:
            raise HTTPException(404, "no such movie")
        return {**_movie(row), "runtime_ms": row[7], **_metadata(db, "movie", movie_id, *row[8:])}

    # A series is listed while one of its episode files is present.
    series_select = (
        "SELECT * FROM (SELECT s.id, s.title, s.year, count(DISTINCT n.id) AS seasons, count(e.id) AS episodes, "
        "max(m.added_at) AS added_at, s.sort_title FROM series s JOIN season n ON n.series_id = s.id "
        "JOIN episode e ON e.season_id = n.id JOIN media m ON m.id = e.media_id AND m.status = 'ok' "
        "GROUP BY s.id)"
    )

    @app.get("/series", **read)
    def list_series(limit: int = Limit, offset: int = Offset, sort: Sort = "title", order: Order = "asc") -> SeriesPage:
        rows, total = page(
            series_select,
            f"SELECT count(*) FROM ({series_select})",
            (),
            _order_by(sort, order, {"title": "sort_title", "year": "year", "added_at": "added_at"}),
            limit,
            offset,
        )
        items = [{"id": i, "title": t, "year": y, "season_count": n, "episode_count": e} for i, t, y, n, e, *_ in rows]
        return {"items": items, "total": total, "limit": limit, "offset": offset}

    @app.get("/series/{series_id}", **read)
    def get_series(series_id: int) -> SeriesDetail:
        row = db.execute(
            f"SELECT s.id, s.title, s.year, s.overview, s.age_rating, s.rating, s.match, s.tmdb_id "
            f"FROM ({series_select}) "
            "JOIN series s USING (id) WHERE id = ?",
            (series_id,),
        ).fetchone()
        if row is None:
            raise HTTPException(404, "no such series")
        seasons = db.execute(
            "SELECT n.id, n.number, n.title, n.overview, count(e.id) FROM season n "
            "JOIN episode e ON e.season_id = n.id "
            "JOIN media m ON m.id = e.media_id AND m.status = 'ok' WHERE n.series_id = ? "
            "GROUP BY n.id ORDER BY n.number",
            (series_id,),
        ).fetchall()
        return {
            "id": row[0],
            "title": row[1],
            "year": row[2],
            "seasons": [
                {"id": i, "number": n, "title": t, "overview": o, "episode_count": c} for i, n, t, o, c in seasons
            ],
            **_metadata(db, "series", series_id, *row[3:]),
        }

    @app.get("/seasons/{season_id}/episodes", **read)
    def list_episodes(season_id: int, limit: int = Limit, offset: int = Offset, order: Order = "asc") -> EpisodePage:
        present = db.execute(
            "SELECT 1 FROM episode e JOIN media m ON m.id = e.media_id AND m.status = 'ok' WHERE e.season_id = ?",
            (season_id,),
        ).fetchone()
        if present is None:  # like /series/{id}: a season whose files are all gone is not listed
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
        items = [
            {
                "id": i,
                "number": n,
                "title": t,
                "overview": o,
                "air_date": a,
                "media_id": mid,
                "stream_url": stream_url(src, p),
            }
            for i, n, t, o, a, _, mid, src, p in rows
        ]
        from_tmdb = any(tmdb_id is not None for *_, tmdb_id, _, _, _ in rows)
        attribution = ATTRIBUTION if from_tmdb else None
        return {"items": items, "total": total, "limit": limit, "offset": offset, "attribution": attribution}

    @app.get("/media", **read)
    def list_media(
        to_review: bool | None = None, limit: int = Limit, offset: int = Offset, order: Order = "asc"
    ) -> MediaPage:
        """The present files; `to_review=true` keeps the ones no recognition rule knew (#104)."""
        where = "status = 'ok'" + ("" if to_review is None else " AND to_review = ?")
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


def _movie(row: tuple) -> dict:
    movie_id, title, year, media_id, source_id, path, added_at, *_ = row
    return {
        "id": movie_id,
        "title": title,
        "year": year,
        "media_id": media_id,
        "stream_url": stream_url(source_id, path),
        "added_at": added_at,
    }


def _metadata(db: sqlite3.Connection, kind: Literal["movie", "series"], item_id: int, *row) -> dict:
    """The Metadata fields of a movie or a series; `row` is (overview, age_rating, rating, match, tmdb_id)."""
    overview, age_rating, rating, match, tmdb_id = row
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
        "attribution": ATTRIBUTION if tmdb_id is not None else None,
    }
