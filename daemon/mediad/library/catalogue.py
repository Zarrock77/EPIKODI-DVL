"""The catalogue: what each indexed file is (movie, or episode of a season of a series), ADR 0005.

After an index run, `update_catalogue` recognises the files whose path changed since their last
recognition (new and renamed files) and writes their catalogue rows. A file keeps its rows through
a rename (same `media.id`). A file that no rule recognises is flagged `to_review`. A `locked` row is
a user correction (#104): it is never overwritten.
"""

import re
import sqlite3
from dataclasses import dataclass

from .paths import clean_relative_path
from .recognize import Recognized, recognize

# Leading articles left out of a sort title (English and French): "The Office" sorts as "office".
_ARTICLE = re.compile(r"^(?:(?:the|an|a|les|le|la|une|un)\s+|l')", re.IGNORECASE)


@dataclass
class CatalogueChanges:
    movies: int = 0  # files recognised as a movie in this run
    episodes: int = 0
    to_review: int = 0


def sort_title(title: str) -> str:
    """Lower case without a leading article; a title that is only an article stays as it is."""
    return _ARTICLE.sub("", title.lower(), count=1) or title.lower()


def update_catalogue(db: sqlite3.Connection, source_id: str) -> CatalogueChanges:
    """Recognise the files of `source_id` not recognised under their current path, in one transaction."""
    pending = db.execute(
        "SELECT id, path FROM media WHERE source_id = ? AND status = 'ok' "
        "AND (recognized_path IS NULL OR recognized_path != path) ORDER BY id",
        (source_id,),
    ).fetchall()
    changes = CatalogueChanges()
    if not pending:
        return changes
    db.execute("BEGIN")
    try:
        for media_id, path in pending:
            if _is_locked(db, media_id):  # a user correction: the file is what the user said
                db.execute("UPDATE media SET to_review = 0 WHERE id = ?", (media_id,))
            else:
                _write(db, media_id, path, changes)
            db.execute("UPDATE media SET recognized_path = ? WHERE id = ?", (path, media_id))
        _drop_empty(db)
        db.execute("COMMIT")
    except BaseException:
        db.execute("ROLLBACK")
        raise
    return changes


def _is_locked(db: sqlite3.Connection, media_id: int) -> bool:
    return (
        db.execute(
            "SELECT 1 FROM movie WHERE media_id = ? AND locked = 1 "
            "UNION ALL SELECT 1 FROM episode WHERE media_id = ? AND locked = 1",
            (media_id, media_id),
        ).fetchone()
        is not None
    )


def _write(db: sqlite3.Connection, media_id: int, path: str, changes: CatalogueChanges) -> None:
    # A path the stream route refuses ("AC\DC.mkv") could not be played: to review, not catalogued.
    found = recognize(path) if clean_relative_path(path) else Recognized(kind="unknown", title=path)
    if found.kind == "movie":
        db.execute("DELETE FROM episode WHERE media_id = ?", (media_id,))
        db.execute(
            "INSERT INTO movie (media_id, title, sort_title, year) VALUES (?, ?, ?, ?) "
            "ON CONFLICT (media_id) DO UPDATE SET title = excluded.title, sort_title = excluded.sort_title, "
            "year = excluded.year, "
            # another title is another movie: ask TMDB again (#99)
            "match = CASE WHEN title = excluded.title AND year IS excluded.year THEN match END",
            (media_id, found.title, sort_title(found.title), found.year),
        )
        changes.movies += 1
    elif found.kind == "episode":
        db.execute("DELETE FROM movie WHERE media_id = ?", (media_id,))
        season = 1 if found.season is None else found.season  # 0 is the specials
        season_id = _season(db, _series(db, found.title, found.year), season)
        db.execute(
            "INSERT INTO episode (season_id, media_id, number, last_number, title) VALUES (?, ?, ?, ?, ?) "
            "ON CONFLICT (media_id) DO UPDATE SET season_id = excluded.season_id, number = excluded.number, "
            "last_number = excluded.last_number, title = excluded.title",
            (season_id, media_id, found.episode, found.last_episode, found.episode_title),
        )
        db.execute("UPDATE season SET match = NULL WHERE id = ?", (season_id,))  # its new episode is asked (#99)
        changes.episodes += 1
    else:
        db.execute("DELETE FROM movie WHERE media_id = ?", (media_id,))
        db.execute("DELETE FROM episode WHERE media_id = ?", (media_id,))
        changes.to_review += 1
    db.execute("UPDATE media SET to_review = ? WHERE id = ?", (int(found.kind == "unknown"), media_id))


def _series(db: sqlite3.Connection, title: str, year: int | None) -> int:
    """The series with this sort title, created when missing.

    With a year: the series of that year, else a series without a year, which then takes this year
    (so that a second year cannot join it: Doctor Who 1963 and 2005 stay two series). Without a
    year: the series without a year, else the oldest series of that title.
    """
    key = sort_title(title)
    if year is None:
        row = db.execute(
            "SELECT id FROM series WHERE sort_title = ? ORDER BY year IS NOT NULL, id LIMIT 1", (key,)
        ).fetchone()
    else:
        row = db.execute(
            "SELECT id FROM series WHERE sort_title = ? AND (year = ? OR year IS NULL) "
            "ORDER BY year IS NULL, id LIMIT 1",
            (key, year),
        ).fetchone()
        if row:
            db.execute("UPDATE series SET year = ? WHERE id = ? AND year IS NULL AND locked = 0", (year, row[0]))
    if row:
        return row[0]
    return db.execute("INSERT INTO series (title, sort_title, year) VALUES (?, ?, ?)", (title, key, year)).lastrowid


def _season(db: sqlite3.Connection, series_id: int, number: int) -> int:
    db.execute("INSERT OR IGNORE INTO season (series_id, number) VALUES (?, ?)", (series_id, number))
    return db.execute("SELECT id FROM season WHERE series_id = ? AND number = ?", (series_id, number)).fetchone()[0]


def _drop_empty(db: sqlite3.Connection) -> None:
    """A season left without episodes goes, then a series left without seasons, unless it is locked."""
    db.execute("DELETE FROM season WHERE id NOT IN (SELECT season_id FROM episode)")
    db.execute("DELETE FROM series WHERE locked = 0 AND id NOT IN (SELECT series_id FROM season)")
