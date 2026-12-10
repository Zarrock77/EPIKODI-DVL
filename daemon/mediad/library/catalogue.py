"""The catalogue: what each indexed file is (movie, episode of a season of a series, or track), ADR 0005.

After an index run, `update_catalogue` recognises the files whose path changed since their last
recognition (new and renamed files), and the audio files whose tags were read again (changed files),
and writes their catalogue rows. A video is recognised from its name (`recognize`); a track from its
tags, completed by its folder tree (`music`, docs/daemon/music.md). A file keeps its rows through
a rename (same `media.id`). A file that no rule recognises is flagged `to_review`. A `locked` row is
a user correction (#104): it is never overwritten.
"""

import logging
import re
import sqlite3
from collections.abc import Mapping
from dataclasses import dataclass
from pathlib import PurePosixPath

from . import images
from .music import TrackInfo, from_folders, is_audio
from .paths import clean_relative_path
from .recognize import Recognized, recognize

log = logging.getLogger("mediad.catalogue")  # media ids only, never a path

# Leading articles left out of a sort title (English and French): "The Office" sorts as "office".
_ARTICLE = re.compile(r"^(?:(?:the|an|a|les|le|la|une|un)\s+|l')", re.IGNORECASE)


@dataclass
class CatalogueChanges:
    movies: int = 0  # files recognised as a movie in this run
    episodes: int = 0
    tracks: int = 0
    to_review: int = 0


@dataclass(frozen=True)
class AudioRead:
    """What the walk read in an audio file: its tags (None when it has none) and its saved cover.

    `read` is False when the file could not be read now (locked, a share hiccup): its track is kept as it
    is, or built from its folders when it has none, and it is read again at the next run.
    """

    tags: TrackInfo | None
    cover: images.Saved | None = None
    read: bool = True


def sort_title(title: str) -> str:
    """Lower case without a leading article; a title that is only an article stays as it is."""
    return _ARTICLE.sub("", title.lower(), count=1) or title.lower()


def update_catalogue(
    db: sqlite3.Connection, source_id: str, audio: Mapping[str, AudioRead] | None = None
) -> CatalogueChanges:
    """Recognise the files of `source_id` not recognised under their current path, in one transaction.

    `audio` holds what this index run read in audio files, by path: those files are written again. Each
    file is written in a savepoint of its own: one that fails (a value SQLite refuses) is logged, left
    to the next run, and never stops the others.
    """
    audio = audio or {}
    changes = CatalogueChanges()
    db.execute("BEGIN")
    try:
        for path in audio:  # a changed file keeps its path: its tags are written again all the same
            db.execute("UPDATE media SET recognized_path = NULL WHERE source_id = ? AND path = ?", (source_id, path))
        pending = db.execute(
            "SELECT id, path FROM media WHERE source_id = ? AND status = 'ok' "
            "AND (recognized_path IS NULL OR recognized_path != path) ORDER BY id",
            (source_id,),
        ).fetchall()
        for media_id, path in pending:
            db.execute("SAVEPOINT file")
            try:
                if _recognize(db, media_id, path, audio, changes):
                    db.execute("UPDATE media SET recognized_path = ? WHERE id = ?", (path, media_id))
            except Exception as exc:
                db.execute("ROLLBACK TO file")
                log.warning("media %d not catalogued, tried again at the next run (%s)", media_id, type(exc).__name__)
            db.execute("RELEASE file")
        _drop_empty(db)
        db.execute("COMMIT")
    except BaseException:
        db.execute("ROLLBACK")
        raise
    return changes


def _recognize(
    db: sqlite3.Connection, media_id: int, path: str, audio: Mapping[str, AudioRead], changes: CatalogueChanges
) -> bool:
    """Write the catalogue rows of one file; False when it must be read again at the next run."""
    if _is_locked(db, media_id):  # a user correction: the file is what the user said
        db.execute("UPDATE media SET to_review = 0 WHERE id = ?", (media_id,))
    elif is_audio(path):
        # A pending file this run did not read is in a folder the walk skipped: it is not read now either.
        read = audio.get(path, AudioRead(None, read=False))
        has_track = db.execute("SELECT 1 FROM track WHERE media_id = ?", (media_id,)).fetchone()
        if read.read or not has_track:  # a file not read now keeps its tags of the last run
            _write_track(db, media_id, path, read, changes)
        return read.read
    else:
        _write(db, media_id, path, changes)
    return True


def _is_locked(db: sqlite3.Connection, media_id: int) -> bool:
    return (
        db.execute(
            "SELECT 1 FROM movie WHERE media_id = ? AND locked = 1 "
            "UNION ALL SELECT 1 FROM episode WHERE media_id = ? AND locked = 1 "
            "UNION ALL SELECT 1 FROM track WHERE media_id = ? AND locked = 1",
            (media_id, media_id, media_id),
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


def _write_track(db: sqlite3.Connection, media_id: int, path: str, read: AudioRead, changes: CatalogueChanges) -> None:
    """The track of an audio file: its tags, the fields they miss taken from its folders (docs/daemon/music.md)."""
    info = (read.tags or TrackInfo()).completed_by(from_folders(path))
    album_id = None
    if info.album:
        album_artist = info.album_artist or info.artist
        album_id = _album(db, _artist(db, album_artist), info.album, info.year)
        if info.genre:
            db.execute("INSERT OR IGNORE INTO genre (name) VALUES (?)", (info.genre,))
            db.execute(
                "INSERT OR IGNORE INTO album_genre (album_id, genre_id) SELECT ?, id FROM genre WHERE name = ?",
                (album_id, info.genre),
            )
        if read.cover:  # the first cover found becomes the album's; a locked album keeps its own
            db.execute(
                "UPDATE album SET cover_image_id = ? WHERE id = ? AND cover_image_id IS NULL AND locked = 0",
                (images.link_saved(db, read.cover), album_id),
            )
    db.execute(
        "INSERT INTO track (media_id, album_id, artist_id, title, disc, number, duration_ms) "
        "VALUES (?, ?, ?, ?, ?, ?, ?) ON CONFLICT (media_id) DO UPDATE SET album_id = excluded.album_id, "
        "artist_id = excluded.artist_id, title = excluded.title, disc = excluded.disc, number = excluded.number, "
        "duration_ms = excluded.duration_ms",
        (
            media_id, album_id, _artist(db, info.artist), info.title or PurePosixPath(path).stem, info.disc,
            info.number, info.duration_ms,
        ),
    )  # fmt: skip
    db.execute("UPDATE media SET to_review = 0 WHERE id = ?", (media_id,))
    changes.tracks += 1


def _artist(db: sqlite3.Connection, name: str | None) -> int | None:
    if name is None:
        return None
    db.execute("INSERT OR IGNORE INTO artist (name, sort_name) VALUES (?, ?)", (name, sort_title(name)))
    return db.execute("SELECT id FROM artist WHERE name = ?", (name,)).fetchone()[0]


def _album(db: sqlite3.Connection, artist_id: int | None, title: str, year: int | None) -> int:
    """The album of this artist and title, created when missing; a year fills an album that has none."""
    row = db.execute(  # the expression of the index `album_identity`, so the lookup uses it
        "SELECT id FROM album WHERE coalesce(artist_id, 0) = coalesce(?, 0) AND title = ?", (artist_id, title)
    ).fetchone()
    if row:
        db.execute("UPDATE album SET year = ? WHERE id = ? AND year IS NULL AND locked = 0", (year, row[0]))
        return row[0]
    return db.execute(
        "INSERT INTO album (artist_id, title, sort_title, year) VALUES (?, ?, ?, ?)",
        (artist_id, title, sort_title(title), year),
    ).lastrowid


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
    """A season left without episodes goes, then a series left without seasons, unless it is locked.

    Likewise an album left without tracks, then an artist with neither a track nor an album.
    """
    db.execute("DELETE FROM season WHERE id NOT IN (SELECT season_id FROM episode)")
    db.execute("DELETE FROM series WHERE locked = 0 AND id NOT IN (SELECT series_id FROM season)")
    db.execute(
        "DELETE FROM album WHERE locked = 0 AND id NOT IN (SELECT album_id FROM track WHERE album_id IS NOT NULL)"
    )
    db.execute(
        "DELETE FROM artist WHERE id NOT IN (SELECT artist_id FROM track WHERE artist_id IS NOT NULL) "
        "AND id NOT IN (SELECT artist_id FROM album WHERE artist_id IS NOT NULL)"
    )
