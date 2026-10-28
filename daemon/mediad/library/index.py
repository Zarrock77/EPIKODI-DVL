"""Index the files of a source in the database: the first scan and the later ones are the same diff.

shortcut: a renamed file is one deletion plus one addition (no fingerprint yet), so its progress is lost;
add the fingerprint of the data model when playback resume needs it.
"""

import sqlite3
from collections.abc import Iterable
from dataclasses import dataclass
from datetime import UTC, datetime

from .webdav import Entry


@dataclass
class Changes:
    added: int = 0
    modified: int = 0
    deleted: int = 0


def apply_scan(db: sqlite3.Connection, source_id: str, entries: Iterable[Entry], complete: bool = True) -> Changes:
    """Bring the media of `source_id` in line with `entries`; only the differences are written.

    A file that disappeared is marked `missing`, not deleted. When the walk skipped folders
    (`complete` False) nothing is marked missing: their files were simply not seen.
    """
    known = {
        path: (size, mtime, status)
        for path, size, mtime, status in db.execute(
            "SELECT path, size, mtime, status FROM media WHERE source_id = ?", (source_id,)
        )
    }
    changes = Changes()
    now = datetime.now(UTC).isoformat()
    seen = set()
    db.execute("BEGIN")
    try:
        for e in entries:
            seen.add(e.path)
            if e.path not in known:
                db.execute(
                    "INSERT INTO media (source_id, path, size, mtime, added_at) VALUES (?, ?, ?, ?, ?)",
                    (source_id, e.path, e.size, e.mtime, now),
                )
                changes.added += 1
            elif known[e.path] != (e.size, e.mtime, "ok"):
                db.execute(
                    "UPDATE media SET size = ?, mtime = ?, status = 'ok' WHERE source_id = ? AND path = ?",
                    (e.size, e.mtime, source_id, e.path),
                )
                # A file back after being missing is an addition for the user, not a change.
                if known[e.path][2] == "missing":
                    changes.added += 1
                else:
                    changes.modified += 1
        if complete:
            for path, (_, _, status) in known.items():
                if path not in seen and status == "ok":
                    db.execute(
                        "UPDATE media SET status = 'missing' WHERE source_id = ? AND path = ?", (source_id, path)
                    )
                    changes.deleted += 1
        db.execute("COMMIT")
    except BaseException:
        db.execute("ROLLBACK")
        raise
    return changes
