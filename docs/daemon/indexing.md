# Daemon: indexing a source

Part of the [daemon documentation](README.md). Table: [data-model.md](data-model.md).

## How it works

`POST /sources/{id}/index` walks the source in the background (WebDAV `PROPFIND`, or the folder of a
local source; video and audio files, see [music.md](music.md), and the subtitle files next to a video, see [subtitles.md](subtitles.md)) and compares what it saw with the `media` rows of the source. The
first scan and the later ones are the same comparison; only the starting point differs (no rows
yet). Adding a source (`POST /sources`) starts its first index the same way.

| Situation | Effect |
|---|---|
| New path | row added (`added`) |
| Same path, different size or `getlastmodified` | row updated (`modified`) |
| Path no longer seen | row kept, `status = missing` (`deleted`), so progress is not lost |
| `missing` file seen again | `status = ok` (counted as `added`) |
| Renamed file (same fingerprint) | the row keeps its id, only its path changes (`renamed`) |
| Renamed file, fingerprint unknown | old path `missing` + new path added |

Unchanged files are not written. The comparison runs in one transaction. The walk runs in a
thread; the database is only touched from the event loop thread ([database.md](database.md#which-thread-uses-the-connection)).

If a sub folder could not be read, nothing is marked `missing` (its files were not seen, not
deleted) and `error` reads `N folders skipped`. If the root cannot be read the state is `failed`.
A complete index (no folder skipped) sets `source.last_scan_at`.

## Local folders

`library/local.py` walks a folder of the machine and yields the same entries as the WebDAV walker:
the path relative to the root with `/` separators (`/Séries/Show/a.mkv`, on Windows too), the size,
and the modification time in nanoseconds as text (only compared for equality).

- When the source is added, its `url` must be an absolute path (`C:\Vidéos` or `/home/me/Videos`;
  `C:Films` and `\Films` are relative on Windows) to an existing folder the daemon can list,
  otherwise `422`. It is saved in the spelling of the system (`C:/Vidéos/` becomes `C:\Vidéos`).
- Every entry is resolved (symlinks and Windows junctions included) and skipped when its target is
  outside the root of the source: such a link is never followed and not reported. A folder reached
  again through a link inside the root is walked once, so a loop ends.
- A sub folder that cannot be listed is skipped and reported (`/Films cannot be read (...)`, relative
  to the root), as on WebDAV; a root that cannot be read fails the index.

## Videos of an extension

A `source` extension that holds `library.add` has a source of its own (`kind` `extension`), created
when it is installed and deleted with it, its films and their progress too. Its index run asks the
running extension for its videos (`source.list`, page by page, format in
[ADR 0006](../adr/0006-extension-runtime-and-isolation.md#note-of-2026-12-14-methods-and-permissions-of-the-api-458))
instead of walking files (`library/extension_videos.py`):

- It runs when the extension first starts, then with `POST /sources/{id}/index`.
- Each video is checked on its own: known fields only, lengths, and `url` and `poster` as `https`
  addresses (port 443, no login, no space) on a host the user accepted with `network:<host>`. An
  invalid one is skipped, logged with the names of the wrong fields, and the others are kept. A page
  holds at most 100 videos, a listing 10 000 videos and 200 pages.
- A video is a normal movie row, so the grids, Home, the resume points and the watched mark work
  as for a file. Its `stream_url` is its own address, which the player opens: the daemon relays
  nothing, and `GET /sources/{id}/stream` answers `404`.
- A video that is gone becomes `missing`. A movie locked by a correction, or completed by a
  provider (`match` set), keeps its details; its address and licence follow the extension.
- When the extension does not answer, is stopped, or gives something that is not a page, the run is
  `failed` and nothing is added or removed.
- **TMDB is not asked** for these videos: the extension gives the details, and nothing replaces
  their licence. Their posters are downloaded into the [image cache](image-cache.md) after the run.

## Fingerprint

`media.fingerprint` is a SHA-256 of the size and of the first and last 64 KB of the file, read with
two `Range` requests, or read from the disk for a local source (never more than 128 KB per file). Only new, changed or not yet fingerprinted
files are read, so a scan without changes costs no extra request. It is `NULL` for an empty file or
when the server does not answer `206`. A new file whose fingerprint matches a file that
disappeared (`missing`, or not seen in a complete walk) is that file renamed: the row is kept, so
the playback progress follows. With an incomplete walk an `ok` row is never taken for a rename source.

## Progress

`GET /sources/{id}/index` returns `state`, `found` (video and audio files seen so far, grows during the walk),
and `added`, `modified`, `deleted`, `renamed`, `to_review` once `state` is `done`. After the diff the
new and renamed files are recognised into the catalogue ([catalogue.md](catalogue.md)). The tags of
the new, changed and not yet catalogued audio files are read during the walk ([music.md](music.md)). A second `POST` while `running` answers `409`.

## Tests

`uv run pytest tests/test_index.py`: first scan, unchanged, modification, deletion and return,
rename with and without fingerprint, incomplete walk, progress route; `tests/test_subtitles.py` for the subtitle files; `tests/test_webdav.py` for the fingerprint itself;
`tests/test_sources.py` for sources kept across a restart and removed with their rows;
`tests/test_extension_videos.py` for the videos of an extension (checks, refresh, migration, posters,
and a real extension under Deno);
`tests/test_local.py` for a temporary local folder with accents in its path (first scan, changed,
renamed and deleted file, unreadable sub folder, links leaving the root, relative or missing
folders, the folder listing). The symlink test is skipped on a Windows account that cannot create
links (no developer mode).

## Known limits

- shortcut: the index progress is in memory and lost at restart (the next index starts again). The
  sources and their `media` rows are in the database (`media.source_id` points to `source`, and a
  deleted source takes its rows with it); `0005_source.sql` dropped the rows written before it, and the
  catalogue rows recognised from them: adding the sources again rebuilds both.
- A source cannot be removed while it is being indexed (`409`): its rows are being written. The
  source of an extension is only removed with the extension (`409`).
- The videos of an extension are films only; series and music are not read.
- shortcut: a file is followed through a rename only when its fingerprint is known (empty file, or a
  server without `Range`: it is not). Two identical files deleted and added together are taken for a rename.
- A server without `Range` support costs one failed read per file at every scan.
- A file reached through a link inside the root of a local source is indexed under both paths.
