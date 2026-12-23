"""What a client sees of the catalogue, for the API routes (`api/catalogue.py`) and the extension methods
(`extensions/methods.py`): only the items whose file is present.

`MOVIES` and `SERIES` are the only place that says which items are visible, the filter of a child profile
included (`rating_allowed`, #454). Both are used as a subquery: `SELECT ... FROM (MOVIES) WHERE ...`.
"""

import sqlite3
from typing import Literal

from ..profiles.parental import rating_allowed
from .tmdb import ATTRIBUTION


def _attribution(item: str) -> str:
    """SQL: the notice to show with the metadata of `item`, of TMDB or of the extension that gave it. A rename
    (match back to NULL) keeps the data, so it keeps the notice too."""
    return f"CASE WHEN {item}.tmdb_id IS NULL THEN {item}.attribution ELSE '{ATTRIBUTION}' END AS attribution"


MOVIES = (
    "SELECT v.id, v.title, v.year, m.id AS media_id, m.source_id, m.path, m.added_at, v.poster_image_id, "
    "v.runtime_ms, v.overview, v.age_rating, v.rating, v.match, v.backdrop_image_id, "
    f"{_attribution('v')}, v.sort_title, m.url "
    f"FROM movie v JOIN media m ON m.id = v.media_id WHERE m.status = 'ok' AND {rating_allowed('v.age_rating')}"
)
# A series is listed while one of its episode files is present.
SERIES = (
    "SELECT s.id, s.title, s.year, count(DISTINCT n.id) AS seasons, count(e.id) AS episodes, "
    "max(m.added_at) AS added_at, s.poster_image_id, s.overview, s.age_rating, s.rating, s.match, "
    f"s.backdrop_image_id, {_attribution('s')}, s.sort_title FROM series s "
    "JOIN season n ON n.series_id = s.id JOIN episode e ON e.season_id = n.id "
    "JOIN media m ON m.id = e.media_id AND m.status = 'ok' "
    f"WHERE {rating_allowed('s.age_rating')} GROUP BY s.id"
)


def movie_row(db: sqlite3.Connection, movie_id: int) -> tuple | None:
    """The columns of `MOVIES`, in order."""
    return db.execute(f"SELECT * FROM ({MOVIES}) WHERE id = ?", (movie_id,)).fetchone()


def series_row(db: sqlite3.Connection, series_id: int) -> tuple | None:
    """The columns of `SERIES`, in order."""
    return db.execute(f"SELECT * FROM ({SERIES}) WHERE id = ?", (series_id,)).fetchone()


def season_rows(db: sqlite3.Connection, series_id: int) -> list[tuple]:
    """(id, number, title, overview, episode_count, poster_image_id) of the seasons with a present episode."""
    return db.execute(
        "SELECT n.id, n.number, n.title, n.overview, count(e.id), n.poster_image_id FROM season n "
        "JOIN episode e ON e.season_id = n.id "
        "JOIN media m ON m.id = e.media_id AND m.status = 'ok' WHERE n.series_id = ? "
        "GROUP BY n.id ORDER BY n.number",
        (series_id,),
    ).fetchall()


def genres_and_cast(
    db: sqlite3.Connection, kind: Literal["movie", "series"], item_id: int
) -> tuple[list[str], list[dict]]:
    # `kind` is a Literal, so only "movie_genre", "series_cast"... reach the SQL.
    genres = db.execute(
        f"SELECT g.name FROM {kind}_genre j JOIN genre g ON g.id = j.genre_id WHERE j.{kind}_id = ? ORDER BY g.name",
        (item_id,),
    ).fetchall()
    cast = db.execute(
        f"SELECT name, character FROM {kind}_cast WHERE {kind}_id = ? ORDER BY position", (item_id,)
    ).fetchall()
    return [name for (name,) in genres], [{"name": name, "character": character} for name, character in cast]


def search(
    db: sqlite3.Connection, query: str, kind: Literal["movie", "series"] | None, limit: int, offset: int
) -> tuple[list[dict], int]:
    """The movies and series whose title holds `query`, any case, by title; and how many there are in all."""
    found = (
        f"SELECT 'movie' AS kind, id, title, year, sort_title FROM ({MOVIES}) UNION ALL "
        f"SELECT 'series', id, title, year, sort_title FROM ({SERIES})"
    )
    where = f"FROM ({found}) WHERE instr(casefold(title), ?) AND kind = coalesce(?, kind)"
    params = (query.casefold(), kind)
    total = db.execute(f"SELECT count(*) {where}", params).fetchone()[0]
    rows = db.execute(
        f"SELECT kind, id, title, year {where} ORDER BY sort_title, kind, id LIMIT ? OFFSET ?",
        (*params, limit, offset),
    ).fetchall()
    return [{"kind": k, "id": i, "title": t, "year": y} for k, i, t, y in rows], total
