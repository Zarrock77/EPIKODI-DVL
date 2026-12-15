# Daemon: database and migrations

Part of the [daemon documentation](README.md). The decision is [ADR 0005](../adr/0005-data-storage-and-image-cache.md);
the tables to come are in [data-model.md](data-model.md).

## The file

- One SQLite file, `MEDIAD_DB` (default `~/.mediad/mediad.db`, see [configuration.md](configuration.md)).
  Its folder is the daemon data folder and is created at startup. Clients never open it: they go
  through the API.
- `mediad/db.py` opens it with the standard library `sqlite3` module, no ORM, in autocommit mode
  (a write that needs several statements opens its own transaction).
- Every connection sets `foreign_keys = ON`, `journal_mode = WAL` (a reader is not blocked by a
  writer) and `busy_timeout = 5000` (a writer waits up to 5 s for another one).
- `create_app()` opens the database and closes it at shutdown. Without `db_path` (the tests), the
  database is in memory and fully migrated, so every test starts from the real schema.

## Which thread uses the connection

The daemon has **one** connection, and only the **event loop thread** uses it:

- every route that reads or writes the database is `async def`, with nothing to await when the work is
  a short query. A plain `def` route would run in a worker thread of FastAPI;
- slow work (walking a source, TMDB, images, extension files) runs in a worker thread through
  `asyncio.to_thread` and touches no table: the loop reads what it needs before, and writes the
  results after;
- a transaction opens and ends without an `await` in between, so no other request runs inside it.

Why: threads sharing a `sqlite3` connection share its transaction and its cached statements. A read in
a worker thread could get an empty result (a `500`, even with no index running), or see the rows of an
index run before its `COMMIT`, with a `total` that disagrees with the page (#432).
`check_same_thread=False` only silences SQLite's own check, because the thread that opens the
connection is not the one that runs the loop in the tests. It does not make sharing safe.

The price: requests wait while the loop runs a query or an index transaction. Recording and
recognising 5,000 new files took about 0.2 s on a development PC (in the database only, without the
walk of the source, which runs in a worker thread). A second connection for reads would be the next
step if that wait ever shows.

`tests/test_concurrent_reads.py` sends the requests of the home screen at the same time during an
index run (with resume points saved for profile 1, so `/continue-watching` has rows to count), and checks
that every route of the catalogue is `async`.

## Migrations

- One SQL file per schema version in `daemon/mediad/migrations/`, named `NNNN_<what>.sql` (lower
  case words and `_`) and numbered from `0001` with no gap. A gap or a misnamed `.sql` file stops
  the daemon.
- The version of a file is `PRAGMA user_version`. At startup the missing files are applied in
  order; each one runs in its own transaction with the new version, so a failing file changes
  nothing and the daemon stops with the SQLite error in one log line (exit code 1). A file that is
  not a SQLite database stops it the same way.
- If the file already holds tables and a migration is pending, it is first copied to
  `mediad.db.bak` next to it (SQLite backup, safe while open). Only the last copy is kept.
- A file at a higher version than the code (an older daemon started on a newer database) stops the
  daemon before anything starts, with a log line and exit code 1. The file is not touched.
- `0001_init.sql` creates `devices` with `CREATE TABLE IF NOT EXISTS`, so a file created before the
  migrations (issue #26, version 0) keeps its paired devices.

## Adding a table

1. Add the next file, for example `0002_library.sql`, with the tables of your story only.
2. Never edit a file that is already on `dev`: fix a mistake with a new file.
3. Do not write `BEGIN`, `COMMIT` or `PRAGMA user_version` in the file: the daemon adds them.
4. Follow the types of ADR 0005 (ISO 8601 UTC text dates, milliseconds, `0`/`1` booleans) and
   update [data-model.md](data-model.md) if the model changes.
5. `uv run pytest tests/test_db.py` applies every file on an empty database; update the expected
   tables of `test_every_migration_applies_on_an_empty_database`.

The packaged executable carries the folder (`--add-data` in `scripts/build_exe.py`), and the
Docker image copies it with the package.

## Tests

`tests/test_db.py`: every migration on an empty database, numbering, connection settings, a
database of issue #26 upgraded with its devices and its backup, a database at the previous version,
a failing migration rolled back, a gap or a misnamed file refused, a newer database refused and
left alone, and the daemon stopping on it or on a file that is not a database.
