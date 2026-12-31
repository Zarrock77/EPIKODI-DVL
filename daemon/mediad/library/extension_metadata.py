"""The `metadata` extensions (#465): ask them for a title TMDB does not know, check what they answer.

`find` is what an enrichment run calls (`enrich.enrich_source`); `candidates` gives every valid
candidate of one extension, for the correction screen (#104). An extension that is not running or that
fails is skipped; `ask_again` brings back the titles it missed when it starts. docs/daemon/enrichment.md.
"""

import logging
import sqlite3
from collections.abc import Awaitable, Callable
from typing import Annotated, Any, Literal

from pydantic import BaseModel, ConfigDict, Field, ValidationError

from ..extensions.manager import ExtensionError
from ..extensions.manifest import shown_text
from .extension_videos import Address, accepted_hosts
from .tmdb import Details, of_year

log = logging.getLogger("mediad.extensions")

Kind = Literal["movie", "series"]
Call = Callable[[str, str, dict], Awaitable[Any]]  # ExtensionManager.call: extension id, method, parameters

# How many times an extension started (`ask_again`). A search that sees it change asks the providers once more:
# the one that started may know its title, and the reset of `ask_again` did not cover a title being searched.
_starts = 0


class CastMember(BaseModel):
    model_config = ConfigDict(extra="forbid", strict=True)

    name: Annotated[str, shown_text(200)]
    character: Annotated[str, shown_text(200)] | None = None


class Candidate(BaseModel):
    model_config = ConfigDict(extra="forbid", strict=True)

    title: Annotated[str, shown_text(200)]
    year: int | None = Field(None, ge=1870, le=2100)
    overview: Annotated[str, shown_text(2000, multiline=True)] | None = None
    age_rating: Literal[0, 10, 12, 16, 18] | None = None
    rating: float | None = Field(None, ge=0, le=10, allow_inf_nan=False)
    genres: list[Annotated[str, shown_text(50)]] = Field([], max_length=10)
    cast: list[CastMember] = Field([], max_length=20)
    poster: Address | None = None


class _Answer(BaseModel):
    model_config = ConfigDict(extra="forbid", strict=True)

    candidates: list[Any] = Field(max_length=10)  # each one is checked on its own
    attribution: Annotated[str, shown_text(200)] | None = None


def providers(db: sqlite3.Connection) -> list[tuple[str, str]]:
    """(id, name) of the installed `metadata` extensions that hold `library.write`, the oldest install first."""
    return db.execute(
        "SELECT x.id, x.name FROM extension x JOIN extension_permission p ON p.extension_id = x.id "
        "WHERE x.type = 'metadata' AND p.permission = 'library.write' ORDER BY x.installed_at, x.id"
    ).fetchall()


async def candidates(
    db: sqlite3.Connection, call: Call, extension_id: str, params: dict
) -> tuple[list[Candidate], str | None]:
    """The valid candidates one extension answers to `metadata.search`, best first, and the notice of its data source.

    An invalid candidate is logged and skipped. ValidationError for an answer that is not a list of
    candidates, ExtensionError for an extension that is not running or that fails.
    """
    answer = _Answer.model_validate(await call(extension_id, "metadata.search", params))
    permissions = db.execute("SELECT permission FROM extension_permission WHERE extension_id = ?", (extension_id,))
    hosts = accepted_hosts(p for (p,) in permissions)
    found = []
    for raw in answer.candidates:
        try:
            found.append(Candidate.model_validate(raw, context=hosts))
        except ValidationError as exc:  # the field names only: the values are the extension's
            fields = sorted({str(e["loc"][0]) if e["loc"] else "candidate" for e in exc.errors()})
            log.warning("extension %s: a candidate is skipped, wrong %r", extension_id, fields)
    return found, answer.attribution


async def find(
    db: sqlite3.Connection, call: Call, language: str, kind: Kind, title: str, year: int | None
) -> Details | None:
    """Ask the metadata extensions one after the other; the details of the first candidate of the right year."""
    params = {"kind": kind, "title": title, "year": year, "language": language}
    while True:
        starts, failed = _starts, []
        for extension_id, name in providers(db):
            try:
                found, notice = await candidates(db, call, extension_id, params)
            except ValidationError:
                log.warning("extension %s: metadata.search did not answer a list of candidates", extension_id)
                continue
            except ExtensionError as exc:  # stopped, or broken
                failed.append((extension_id, exc))
                continue
            best = of_year(found, year, lambda c: str(c.year))
            if best is not None:
                return Details(
                    tmdb_id=None,
                    overview=best.overview,
                    age_rating=best.age_rating,
                    rating=best.rating,
                    genres=best.genres,
                    cast=[(member.name, member.character) for member in best.cast],
                    poster_url=best.poster,
                    extension_id=extension_id,
                    attribution=notice or f"Information given by the extension {name}.",
                )
        if _starts == starts:
            break
    for extension_id, exc in failed:  # no await from here to the write of "not found": `ask_again` sees both
        if db.execute(
            "UPDATE extension SET titles_missed = 1 WHERE id = ? AND titles_missed = 0", (extension_id,)
        ).rowcount:  # once: a stopped extension fails for every title
            log.warning("extension %s misses titles until it starts again: %s", extension_id, exc)
    return None


def ask_again(db: sqlite3.Connection, extension_id: str) -> bool:
    """Make the titles nobody knew pending again, if `extension_id` is a provider that missed some.

    Called each time an extension starts: a search that is running then asks the providers again.
    """
    global _starts
    _starts += 1
    missed = db.execute("SELECT 1 FROM extension WHERE id = ? AND titles_missed = 1", (extension_id,)).fetchone()
    if missed is None or extension_id not in dict(providers(db)):
        return False
    for table in ("movie", "series"):
        db.execute(f"UPDATE {table} SET match = NULL WHERE match = 'none' AND locked = 0")
    # Last: after a crash between these lines, the next start does it again.
    db.execute("UPDATE extension SET titles_missed = 0 WHERE id = ?", (extension_id,))
    return True
