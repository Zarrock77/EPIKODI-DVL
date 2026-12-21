# ADR 0005: Data storage (SQLite) and image cache

- **Status**: proposed, to be reviewed by the group
- **Date**: 2026-10-26
- **Decision makers**: the group (names to be filled in)
- **Depends on**: ADR 0001 (stack: SQLite), ADR 0002 (the daemon is the single authority)

## Context

ADR 0001 chose SQLite and ADR 0002 makes the daemon the only owner of durable state: clients never
read the database or the files (rule in `CLAUDE.md`). The prototype keeps almost everything in memory
(sources with their passwords, scan results). Issue #26 (pull request #206, in review) moves paired
devices to a SQLite file (`MEDIAD_DB`, `~/.mediad/mediad.db`).

The next stories all need the same database: incremental scan (#83), recognition and enrichment
(#96, #98, #99, #101), offline browsing from a cache (#102), playback resume per profile (#123),
profiles and parental control (#130, #131), favourites and playlists (#118), podcasts (#127),
extensions (#135, #137). They must agree on one model before they start, or each one will add its
own tables.

Constraints: offline first (the library must show without internet, #102), a single process writes
(the daemon), Windows and Linux, a PyInstaller executable (ADR 0002), no dependency added for a few
lines (`CLAUDE.md`), and no secret in clear on disk.

## Decision

### 1. One SQLite file, owned by the daemon

- One database file, `MEDIAD_DB` (default `~/.mediad/mediad.db`, from #26), in the daemon **data
  folder** `~/.mediad/`. The data folder also holds `cache/images/` and `cast/` (ADR 0003).
- Access through the standard library `sqlite3` module, with plain SQL in a small repository module
  per area (`library`, `profiles`, `extensions`...). **No ORM**: the model is small, SQL is easy to
  review and to explain at the defence, and SQLAlchemy would be a large dependency to bundle.
- Settings on every connection: `PRAGMA foreign_keys = ON`, `PRAGMA journal_mode = WAL` (readers
  are not blocked by a scan that writes), `PRAGMA busy_timeout = 5000`.
- One connection, used on the event loop thread only (see
  [database.md](../daemon/database.md#which-thread-uses-the-connection)): a background job reads
  and writes through it in short transactions, and its slow work (walking a source, the network)
  runs in a worker thread that does not touch the database.

### 2. Migrations

- Numbered SQL files in `daemon/mediad/migrations/` (`0001_init.sql`, `0002_...sql`), never edited
  once merged.
- The schema version is `PRAGMA user_version`. At startup the daemon applies the missing files in
  order, each in a transaction, then sets `user_version`. A database newer than the code (downgrade)
  stops the daemon with a clear message instead of guessing.
- Before applying a migration to an existing file, the daemon copies it to `mediad.db.bak`.
- The `devices` table created by #26 becomes part of `0001_init.sql` (`CREATE TABLE IF NOT EXISTS`
  keeps existing files working).
- A test applies every migration on an empty database and checks the final schema; another one
  applies them on a database at the previous version.

Alembic was not chosen: it is built around SQLAlchemy, which is not used, and a numbered list of
SQL files is enough for one database owned by one process.

### 3. Data model

The full entity diagram and the field dictionary are in
[`docs/daemon/data-model.md`](../daemon/data-model.md). The main rules:

- **A file and what it is are separate.** `media` is one playable file (or a remote URL for a
  podcast episode): where it is, its size, date and fingerprint for the incremental scan. What the
  file *is* lives in `movie`, `episode` or `track`, which point to their `media`. A wrong recognition
  (#104) then only changes the second part, and a rescan keeps the user's corrections.
- **Catalogue entities**: `movie`; `series`, `season`, `episode`; `artist`, `album`, `track`;
  `podcast`, `podcast_episode`. Provider ids (`tmdb_id`, `mbid`) are columns, so that a lookup is
  not repeated and a correction can be pinned (`locked = 1`: enrichment never overwrites it).
- **Per-profile data** always carries a `profile_id`: `progress` (resume, watched), `favourite`,
  `playlist` and `playlist_item`, `profile_setting`. Deleting a profile deletes them (cascade).
- **Parental control**: `movie`, `series` and `episode` have an `age_rating` (integer age, `NULL`
  when unknown); a profile has `max_age_rating`. The filter is applied in the SQL of every query
  that lists items, not by the clients. Unrated content (`NULL`) is hidden from child profiles by
  default; the final rule is decided and documented by #131
  ([profiles](../daemon/profiles.md#what-a-child-profile-sees)). `episode` has no `age_rating`: it has the one of its
  series.
- **Extensions**: `extension` (from the validated manifest) and `extension_permission` (what the
  user granted at install time). Extension code and assets stay in their folder, not in the database.
- **Identifiers**: `INTEGER PRIMARY KEY` for every table, exposed as is in the API (opaque to
  clients, ADR 0003). `devices` keeps its text id from #26.
- **Types**: dates as ISO 8601 text in UTC, durations and positions as integers in milliseconds,
  booleans as `0`/`1`, file sizes in bytes.

### 4. Image cache

- Images (posters, backdrops, album covers, podcast art) are downloaded **once**,
  when an item is enriched, into `~/.mediad/cache/images/`. The file name is the SHA-256 of the
  source URL plus its extension, so the same image is never stored twice.
- Each image row (`image`) keeps the provider URL, the local file of each size, the byte size and
  `last_used_at`.
- Profile avatars are not in this cache: they are images shipped with the daemon (changed by #299,
  see `docs/daemon/profiles.md`).
- **Two sizes, no resizing in the daemon**: a thumbnail for lists and a large one for detail screens.
  They are fetched in the sizes the providers already offer (TMDB `w185` and `w780`, replacing the
  single `w342` of the prototype; Cover Art Archive `250` and `1200`), so no imaging library is added. Cover art embedded in audio files is
  stored as found, for both sizes.
- Clients only get images from the daemon: `GET /images/{id}?size=thumb|large`, with a long
  `Cache-Control` (the content of an id never changes). The player and the phone never call TMDB.
- **Eviction**: the cache is capped (default 500 MB, `MEDIAD_IMAGE_CACHE_MB`). Above the cap, the
  least recently used files are deleted; their rows stay and are fetched again when needed and
  online.
- **Offline**: metadata is in the database and images on disk, so the library shows without
  internet (#102). An image never fetched answers `404` and the UI shows a neutral placeholder with
  the title (never a broken image). Provider failures never empty or block the library.
- The TMDB and MusicBrainz attribution required by their terms is shown by the UI wherever their
  data is displayed, whatever the cache.

### 5. What stays out of the database

- **Secrets in clear**: source passwords are not stored in a plain column. The `source` row only
  holds a `credential_ref`; how the secret itself is protected (OS keyring or an encryption key kept
  outside the database) is the decision of #91: encrypted with a key file of the data folder, see
  [ADR 0008](0008-share-credential-storage.md). Device tokens stay hashed (ADR 0004).
- **Media files**: never copied into the data folder (cast files of ADR 0003 are temporary and are
  not library items).
- **Short-lived state**: pairing codes, the player connection, scan jobs and the queue live in
  memory. Only the resume position is durable (`progress`), saved about every 10 seconds and on stop.

## Alternatives considered

| Option | Why not |
|---|---|
| SQLAlchemy ORM + Alembic | A heavy dependency to bundle with PyInstaller and to learn; hides the SQL the group must explain; the model is small |
| A lighter ORM or query builder (Peewee, Pony) | Still a dependency and an abstraction for about twenty tables; plain SQL with parameters covers it |
| JSON files per entity | No transactions, no indexes, no joins for filters and parental control; would break with a scan and the API writing at once |
| One table per entity with the file fields inside (no `media` table) | A correction or a rescan would mix "where the file is" and "what it is"; resume and history would need one table per kind |
| Images stored as BLOBs in SQLite | Bloats the database and its backups; files on disk are served directly and evicted easily |
| Resizing images in the daemon (Pillow) | A native dependency for something providers already do; only embedded cover art has no ready thumbnail |
| PostgreSQL or another server | A second service to install and run on a living-room PC; no multi-writer need |

## Consequences

Positive:
- Every story listed above can add its tables as a numbered migration on a shared, documented model.
- The library is browsable offline, and a provider outage only means no new metadata.
- Corrections, progress and favourites survive rescans because files and identities are separate.
- Parental control is enforced in one place, the queries of the daemon.

Negative:
- Plain SQL means writing the mapping between rows and API models by hand, and testing each query.
- Polymorphic links (`favourite` and `playlist_item` point to an item of several kinds) cannot be
  foreign keys; the daemon cleans them when an item is deleted, and a test covers it.
- Migrations are forward only; a mistake is fixed by a new migration, not by editing an old one.
- The image cache can hold up to 500 MB by default, and images evicted while offline stay missing
  until the network is back.

## To validate

- A scan of the demo library (#94) writes while the API keeps answering under 200 ms.
- A database created by the #26 code is upgraded by `0001_init.sql` without losing paired devices.
- The packaged executable (PyInstaller) finds its migrations and creates the data folder on both OS.

## Related decisions

- ADR 0003: control API protocol (identifiers, `GET /images/{id}`, cast folder).
- ADR 0004: pairing and authentication (`devices` table, hashed tokens).
- ADR 0006: extension runtime and isolation (uses `extension` and `extension_permission`).
- ADR 0008: share credential storage (#91).
