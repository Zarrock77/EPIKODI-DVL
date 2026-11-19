# Daemon: indexing a source

Part of the [daemon documentation](README.md). Table: [data-model.md](data-model.md).

## How it works

`POST /sources/{id}/index` walks the share in the background (WebDAV `PROPFIND`, video files only)
and compares what it saw with the `media` rows of the source. The first scan and the later ones are
the same comparison; only the starting point differs (no rows yet).

| Situation | Effect |
|---|---|
| New path | row added (`added`) |
| Same path, different size or `getlastmodified` | row updated (`modified`) |
| Path no longer seen | row kept, `status = missing` (`deleted`), so progress is not lost |
| `missing` file seen again | `status = ok` (counted as `added`) |
| Renamed file (same fingerprint) | the row keeps its id, only its path changes (`renamed`) |
| Renamed file, fingerprint unknown | old path `missing` + new path added |

Unchanged files are not written. The comparison runs in one transaction. The walk runs in a
thread; the database is only touched from the event loop thread.

If a sub folder could not be read, nothing is marked `missing` (its files were not seen, not
deleted) and `error` reads `N folders skipped`. If the root cannot be read the state is `failed`.
A complete index (no folder skipped) sets `source.last_scan_at`.

## Fingerprint

`media.fingerprint` is a SHA-256 of the size and of the first and last 64 KB of the file, read with
two `Range` requests (never more than 128 KB per file). Only new, changed or not yet fingerprinted
files are read, so a scan without changes costs no extra request. It is `NULL` for an empty file or
when the server does not answer `206`. A new file whose fingerprint matches a file that
disappeared (`missing`, or not seen in a complete walk) is that file renamed: the row is kept, so
the playback progress follows. With an incomplete walk an `ok` row is never taken for a rename source.

## Progress

`GET /sources/{id}/index` returns `state`, `found` (videos seen so far, grows during the walk),
and `added`, `modified`, `deleted`, `renamed`, `to_review` once `state` is `done`. After the diff the
new and renamed files are recognised into the catalogue ([catalogue.md](catalogue.md)). A second `POST` while `running` answers `409`.

## Tests

`uv run pytest tests/test_index.py`: first scan, unchanged, modification, deletion and return,
rename with and without fingerprint, incomplete walk, progress route; `tests/test_webdav.py` for the fingerprint itself;
`tests/test_sources.py` for sources kept across a restart and removed with their rows.

## Known limits

- shortcut: the index progress is in memory and lost at restart (the next index starts again). The
  sources and their `media` rows are in the database (`media.source_id` points to `source`, and a
  deleted source takes its rows with it); `0005_source.sql` dropped the rows written before it, and the
  catalogue rows recognised from them: adding the sources again rebuilds both.
- A source cannot be removed while it is being indexed (`409`): its rows are being written.
- shortcut: a file is followed through a rename only when its fingerprint is known (empty file, or a
  server without `Range`: it is not). Two identical files deleted and added together are taken for a rename.
- A server without `Range` support costs one failed read per file at every scan.
- The old `POST /sources/{id}/scan` (list with TMDB metadata) is unchanged; enrichment will move
  onto the indexed rows in its own story.
