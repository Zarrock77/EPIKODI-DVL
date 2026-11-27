"""Playback progress per profile (#123): the resume point of each media and whether it was watched.

`ProgressRecorder` listens to the playback events of the player channel (docs/daemon/events.md), as
a client of /ws/events would, and saves the position of the media that plays for the profile that
was active when it started. The rules are in docs/daemon/progress.md.

shortcut: a save publishes no event; a client reads the catalogue again after `playback.stopped`.
"""

import logging
import re
import sqlite3
import time
from collections.abc import Callable
from dataclasses import dataclass
from datetime import UTC, datetime

from pydantic import BaseModel

log = logging.getLogger("mediad.progress")

SAVE_EVERY = 10.0  # seconds between two saves while a media plays; a pause or a stop saves at once
NO_RESUME_BEFORE_MS = 30_000  # stopped in the first 30 seconds: no resume point
WATCHED_PERCENT = 90  # past 90 % of the duration: watched, and the resume point is cleared

_LIBRARY_ID = re.compile(r"[1-9][0-9]{0,17}")  # a media id of the library, as the player sends it


class Progress(BaseModel):
    """Where the active profile is in one media; the default is a media it never played."""

    resume_position_ms: int | None = None  # null: no resume point, start from the beginning
    duration_ms: int | None = None  # as the player measured it; null until known
    watched: bool = False


def as_progress(position_ms: int, duration_ms: int, watched: int) -> Progress:
    """A `progress` row as the API shows it: a 0 there is a null here."""
    return Progress(resume_position_ms=position_ms or None, duration_ms=duration_ms or None, watched=bool(watched))


def progress_of(db: sqlite3.Connection, media_ids: list[int]) -> dict[int, Progress]:
    """The progress of the active profile in those of `media_ids` it played (none without an active profile)."""
    if not media_ids:
        return {}
    marks = ", ".join("?" * len(media_ids))
    rows = db.execute(
        "SELECT p.media_id, p.position_ms, p.duration_ms, p.watched FROM progress p "
        f"JOIN active_profile a ON a.profile_id = p.profile_id WHERE p.media_id IN ({marks})",
        media_ids,
    )
    return {media_id: as_progress(position, duration, watched) for media_id, position, duration, watched in rows}


def save_progress(
    db: sqlite3.Connection,
    profile_id: int,
    media_id: int,
    position_ms: int,
    duration_ms: int,
    stop: str | None = None,
) -> None:
    """Save where `profile_id` is in `media_id`, applying the watched and first-seconds rules.

    `stop` is the reason of a `playback.stopped` (`stopped`, `ended` or `error`), None for a save while
    the media plays or is paused. `ended` is a player that reached the end, which is watched even when
    the duration is unknown.
    """
    watched = stop == "ended" or (duration_ms > 0 and position_ms * 100 >= duration_ms * WATCHED_PERCENT)
    early = not watched and position_ms < NO_RESUME_BEFORE_MS
    # In the first seconds, only the viewer stopping clears an older resume point: a pause, a regular
    # save or an error (a source that is down, a player that crashed or left) keeps it.
    keep_resume = early and stop != "stopped"
    now = datetime.now(UTC).isoformat(timespec="milliseconds")  # two saves in one second keep their order
    db.execute(
        "INSERT INTO progress (profile_id, media_id, position_ms, duration_ms, watched, watched_at, updated_at) "
        "VALUES (?, ?, ?, ?, ?, ?, ?) ON CONFLICT (profile_id, media_id) DO UPDATE SET "
        "position_ms = CASE WHEN ? THEN position_ms ELSE excluded.position_ms END, "
        "duration_ms = coalesce(nullif(excluded.duration_ms, 0), duration_ms), "  # an unknown one keeps the last
        "watched = max(watched, excluded.watched), "  # a media seen once stays watched
        "watched_at = coalesce(excluded.watched_at, watched_at), "
        "updated_at = excluded.updated_at",
        (
            profile_id,
            media_id,
            0 if watched or early else position_ms,
            duration_ms,
            int(watched),
            now if watched else None,
            now,
            keep_resume,
        ),
    )


@dataclass
class _Session:
    """The media that plays, for the profile that started it."""

    profile_id: int
    media_id: int
    duration_ms: int
    saved_at: float  # clock() of the last save, or of the start
    position_ms: int = 0


class ProgressRecorder:
    """Saves the position of the media that plays: every SAVE_EVERY seconds, on pause and on stop.

    A stop covers the end of the media, a new media replacing it, an error, and a player that
    disconnects or is replaced: the player channel publishes `playback.stopped` for each of them.
    A failed save is logged and never stops the playback.
    """

    def __init__(self, db: sqlite3.Connection, clock: Callable[[], float] = time.monotonic) -> None:
        self._db = db
        self._clock = clock
        self._session: _Session | None = None

    def listen(self, type_: str, fields: dict) -> None:
        """Called with each event of the player channel (its type and fields), before it is published."""
        if type_ == "playback.started":
            self._session = self._begin(fields["media_id"], fields["duration_ms"])
            return
        session = self._session
        if session is None:  # nothing to save: a cast, a file outside the library, or no active profile
            return
        if "position_ms" in fields:
            session.position_ms = fields["position_ms"]
        if fields.get("duration_ms"):  # 0 until the player knows it
            session.duration_ms = fields["duration_ms"]
        match type_:
            case "playback.position" if self._clock() - session.saved_at >= SAVE_EVERY:
                self._save(session)
            case "playback.paused":
                self._save(session)
            case "playback.stopped":
                self._session = None
                self._save(session, stop=fields["reason"])

    def _begin(self, media_id: str | None, duration_ms: int) -> _Session | None:
        """The session of a library media for the active profile, or None when there is nothing to save."""
        if media_id is None or not _LIBRARY_ID.fullmatch(media_id):
            return None
        try:
            row = self._db.execute(
                "SELECT profile_id FROM active_profile "
                "WHERE profile_id IS NOT NULL AND EXISTS (SELECT 1 FROM media WHERE id = ?)",
                (int(media_id),),
            ).fetchone()
        except sqlite3.Error as exc:
            log.warning("progress of media %s not followed: %s", media_id, exc)
            return None
        if row is None:
            return None
        # The profile is chosen once: a profile switch during the playback does not move its progress.
        return _Session(profile_id=row[0], media_id=int(media_id), duration_ms=duration_ms, saved_at=self._clock())

    def _save(self, session: _Session, stop: str | None = None) -> None:
        session.saved_at = self._clock()
        try:
            save_progress(
                self._db, session.profile_id, session.media_id, session.position_ms, session.duration_ms, stop
            )
        except sqlite3.IntegrityError:  # its profile or its file was deleted during the playback
            if self._session is session:
                self._session = None
        except sqlite3.Error as exc:  # kept: the next save tries again
            log.warning("progress of media %d not saved: %s", session.media_id, exc)
