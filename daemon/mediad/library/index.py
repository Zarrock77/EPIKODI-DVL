"""Index the files of a source in the database: the first scan and the later ones are the same diff.

shortcut: a file is followed through a rename only when its fingerprint is known (the server answers
`Range` requests, the file is not empty); two identical files deleted and added together are taken
for a rename. Revisit when the recognition or enrichment needs a stronger identity.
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
    renamed: int = 0


def apply_scan(db: sqlite3.Connection, source_id: str, entries: Iterable[Entry], complete: bool = True) -> Changes:
    """Bring the media of `source_id` in line with `entries`; only the differences are written.

    A file that disappeared is marked `missing`, not deleted. A new file with the fingerprint of a
    file that disappeared is that file renamed: its row keeps its id (so the progress follows).
    When the walk skipped folders (`complete` False) nothing is marked missing: their files were
    simply not seen.
    """
    entries = list(entries)
    seen = {e.path for e in entries}
    known = {
        path: (size, mtime, status, fingerprint)
        for path, size, mtime, status, fingerprint in db.execute(
            "SELECT path, size, mtime, status, fingerprint FROM media WHERE source_id = ?", (source_id,)
        )
    }
    # Rows that may have been renamed: not seen, with a fingerprint. An `ok` row only counts when the
    # walk was complete (an unread folder says nothing); a `missing` one was already gone.
    gone: dict[str, list[str]] = {}
    for path, (_, _, status, fingerprint) in known.items():
        if path not in seen and fingerprint and (complete or status == "missing"):
            gone.setdefault(fingerprint, []).append(path)
    moved: set[str] = set()
    changes = Changes()
    now = datetime.now(UTC).isoformat()
    db.execute("BEGIN")
    try:
        for e in entries:
            if e.path not in known:
                if e.fingerprint and gone.get(e.fingerprint):
                    old = gone[e.fingerprint].pop(0)
                    db.execute(
                        "UPDATE media SET path = ?, size = ?, mtime = ?, status = 'ok' "
                        "WHERE source_id = ? AND path = ?",
                        (e.path, e.size, e.mtime, source_id, old),
                    )
                    moved.add(old)
                    changes.renamed += 1
                else:
                    db.execute(
                        "INSERT INTO media (source_id, path, size, mtime, fingerprint, added_at) "
                        "VALUES (?, ?, ?, ?, ?, ?)",
                        (source_id, e.path, e.size, e.mtime, e.fingerprint, now),
                    )
                    changes.added += 1
            elif known[e.path][:3] != (e.size, e.mtime, "ok"):
                db.execute(
                    "UPDATE media SET size = ?, mtime = ?, status = 'ok', fingerprint = ? "
                    "WHERE source_id = ? AND path = ?",
                    (e.size, e.mtime, e.fingerprint, source_id, e.path),
                )
                # A file back after being missing is an addition for the user, not a change.
                if known[e.path][2] == "missing":
                    changes.added += 1
                else:
                    changes.modified += 1
            elif e.fingerprint and e.fingerprint != known[e.path][3]:  # an unchanged file seen for the first time
                db.execute(
                    "UPDATE media SET fingerprint = ? WHERE source_id = ? AND path = ?",
                    (e.fingerprint, source_id, e.path),
                )
        if complete:
            for path, (_, _, status, _) in known.items():
                if path not in seen and path not in moved and status == "ok":
                    db.execute(
                        "UPDATE media SET status = 'missing' WHERE source_id = ? AND path = ?", (source_id, path)
                    )
                    changes.deleted += 1
        db.execute("COMMIT")
    except BaseException:
        db.execute("ROLLBACK")
        raise
    return changes
