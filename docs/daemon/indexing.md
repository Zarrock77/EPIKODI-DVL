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
| Renamed file | old path `missing` + new path added |

Unchanged files are not written. The comparison runs in one transaction. The walk runs in a
thread; the database is only touched from the event loop thread.

If a sub folder could not be read, nothing is marked `missing` (its files were not seen, not
deleted) and `error` reads `N folders skipped`. If the root cannot be read the state is `failed`.

## Progress

`GET /sources/{id}/index` returns `state`, `found` (videos seen so far, grows during the walk),
and `added`, `modified`, `deleted` once `state` is `done`. A second `POST` while `running` answers `409`.

## Tests

`uv run pytest tests/test_index.py`: first scan, unchanged, modification, deletion and return,
rename, incomplete walk, progress route.

## Known limits

- shortcut: sources are still in memory (#91), so `media.source_id` is the in-memory id and the
  rows are orphaned after a restart; progress is also lost at restart.
- shortcut: no `fingerprint`, so a rename loses the progress of the file.
- The old `POST /sources/{id}/scan` (list with TMDB metadata) is unchanged; enrichment will move
  onto the indexed rows in its own story.
