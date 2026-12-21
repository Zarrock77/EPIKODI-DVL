"""The SQLite database of the daemon and its migrations (ADR 0005).

Migrations are the numbered files of mediad/migrations/ (`0001_init.sql`, `0002_...sql`), never
edited once merged. The schema version is `PRAGMA user_version`: at startup the missing files are
applied in order, each in its own transaction that also sets the version.
"""

import logging
import re
import sqlite3
from pathlib import Path

log = logging.getLogger("mediad.db")

MIGRATIONS = Path(__file__).parent / "migrations"
_NAME = re.compile(r"\d{4}_[a-z0-9_]+\.sql")


class DatabaseTooNew(RuntimeError):
    """The file was written by a newer daemon: running older code on it could damage it."""


def migrations(folder: Path = MIGRATIONS) -> list[Path]:
    """The migration files in order; their numbers must be 1, 2, 3... with no gap."""
    files = sorted(folder.glob("*.sql"))
    for path in files:  # a misnamed file would otherwise be skipped without a word
        if not _NAME.fullmatch(path.name):
            raise RuntimeError(f"migration {path.name} must be named NNNN_lower_case_words.sql")
    for expected, path in enumerate(files, start=1):
        if int(path.name[:4]) != expected:
            raise RuntimeError(f"migration {expected:04d} is missing before {path.name}")
    return files


def connect(path: str) -> sqlite3.Connection:
    """Open `path` (or ":memory:") with the settings of ADR 0005, in autocommit mode."""
    # One connection, only used from the event loop thread (docs/daemon/database.md); SQLite's own check is off
    # because the thread that opens it is not the one that runs the loop (tests).
    db = sqlite3.connect(path, check_same_thread=False, isolation_level=None)
    db.execute("PRAGMA foreign_keys = ON")
    db.execute("PRAGMA journal_mode = WAL")  # readers are not blocked by a writing scan (ignored in memory)
    db.execute("PRAGMA busy_timeout = 5000")
    # SQLite's lower() and LIKE only know ASCII: a title search needs "é" to match "É".
    db.create_function("casefold", 1, str.casefold, deterministic=True)
    return db


def migrate(db: sqlite3.Connection, folder: Path = MIGRATIONS, backup: Path | None = None) -> int:
    """Apply the missing migrations and return the schema version.

    When `backup` is given and the database already holds tables, it is copied there first.
    """
    files = migrations(folder)
    version = db.execute("PRAGMA user_version").fetchone()[0]
    if version > len(files):
        raise DatabaseTooNew(
            f"the database is at schema version {version}, this daemon only knows up to {len(files)}: "
            "use a newer daemon, or restore a backup"
        )
    pending = files[version:]
    if not pending:
        return version
    if backup and db.execute("SELECT 1 FROM sqlite_master LIMIT 1").fetchone():
        copy = sqlite3.connect(backup)
        try:
            db.backup(copy)
        finally:
            copy.close()
        log.info("database copied to %s before migrating", backup)
    for number, path in enumerate(pending, start=version + 1):
        # executescript would commit an open transaction first, so the script holds its own.
        try:
            db.executescript(f"BEGIN;\n{path.read_text(encoding='utf-8')}\nPRAGMA user_version = {number};\nCOMMIT;")
        except sqlite3.Error:
            if db.in_transaction:
                db.execute("ROLLBACK")
            raise
        log.info("database migrated to version %d (%s)", number, path.name)
    return len(files)


def open_database(path: Path | None) -> sqlite3.Connection:
    """Open the database file at `path` (in memory when None), creating its folder, and migrate it."""
    if path is None:
        db = connect(":memory:")
        migrate(db)
        return db
    path.parent.mkdir(parents=True, exist_ok=True)
    log.info("database %s", path)
    db = connect(str(path))
    try:
        migrate(db, backup=path.with_name(path.name + ".bak"))
    except Exception:
        db.close()
        raise
    return db
