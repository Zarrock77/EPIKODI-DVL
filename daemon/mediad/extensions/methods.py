"""The daemon methods of the library and the player (#459, ADR 0006, note of #458).

`rpc.Channel` checks the permission and the parameters before a method runs. No result holds a file
path, a stream URL, a resume point or a watched mark, and no method gives the player something to open.
"""

import sqlite3
from typing import Literal

from pydantic import BaseModel, Field

from ..library import queries
from ..library.tmdb import ATTRIBUTION
from ..playback.player import CommandRefused, PlayerChannel, SeekRequest, VolumeRequest
from .manager import METHODS
from .rpc import Method

Kind = Literal["movie", "series"]
MAX_INTEGER = 2**63 - 1  # what an SQLite integer holds


class SearchParams(BaseModel):
    query: str = Field(min_length=1, max_length=100)
    kind: Kind | None = None
    limit: int = Field(default=20, ge=1, le=50)
    offset: int = Field(default=0, ge=0, le=MAX_INTEGER)


class GetParams(BaseModel):
    kind: Kind
    id: int = Field(ge=0, le=MAX_INTEGER)


def daemon_methods(db: sqlite3.Connection, player: PlayerChannel) -> dict[str, Method]:
    """Every method the daemon offers to extensions."""

    def search(params: SearchParams) -> dict:
        items, total = queries.search(db, params.query, params.kind, params.limit, params.offset)
        return {"items": items, "total": total}

    def get(params: GetParams) -> dict:
        row = (queries.movie_row if params.kind == "movie" else queries.series_row)(db, params.id)
        if row is None:
            what = "movie" if params.kind == "movie" else "series"
            raise CommandRefused(f"no such {what}", "not_found")
        if params.kind == "movie":
            _, title, year, *_, runtime_ms, overview, age_rating, rating, _, _, tmdb_id, _, _ = row
            more = {"runtime_ms": runtime_ms}
        else:
            _, title, year, *_, overview, age_rating, rating, _, _, tmdb_id, _ = row
            seasons = queries.season_rows(db, params.id)
            more = {"seasons": [{"number": s[1], "episode_count": s[4]} for s in seasons]}
        genres, cast = queries.genres_and_cast(db, params.kind, params.id)
        return {
            "kind": params.kind,
            "id": params.id,
            "title": title,
            "year": year,
            "overview": overview,
            "age_rating": age_rating,
            "rating": rating,
            "genres": genres,
            "cast": cast,
            "attribution": ATTRIBUTION if tmdb_id is not None else None,
            **more,
        }

    def command(type_: str) -> Method:
        return Method("player.control", lambda params: player.send({"type": type_}))

    return {
        **METHODS,
        "library.search": Method("library.read", search, SearchParams),
        "library.get": Method("library.read", get, GetParams),
        "player.pause": command("pause"),
        "player.resume": command("resume"),
        "player.stop": command("stop"),
        "player.seek": Method("player.control", lambda p: player.seek(p.position_ms, p.delta_ms), SeekRequest),
        "player.volume": Method(
            "player.control", lambda p: player.set_volume(p.level, p.delta, p.muted), VolumeRequest
        ),
    }
