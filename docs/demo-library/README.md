# Demo library

## Purpose

The media shown at the defence and used during development: free movies, one series, music tracks
and podcast feeds, each with its licence checked at its source. No media file is committed: a
manifest says where to download each file, its checksum, the name it gets once installed and, for a
video, what the file name recognition must find in that name.

## Files

| Path | Role |
|---|---|
| `daemon/scripts/demo_library.toml` | The manifest: every item with its licence, download link, size, SHA-256, codecs, installed name and expected recognition |
| `daemon/scripts/install_demo_library.py` | Downloads, checks and installs the library, writes its `LICENCES.md` |
| `daemon/compose.yaml` | Serves the installed library read-only over WebDAV behind a login, in a container ([share.md](share.md)) |
| `daemon/media-demo/` (ignored by git) | Where the install script puts the library; `daemon/scripts/demo_webdav.py` serves this folder |

## Pages

| Page | Subject |
|---|---|
| [media.md](media.md) | What was chosen and why, sizes, how each licence was checked, what was left out |
| [manifest.md](manifest.md) | Format of the manifest, how to add or change an item |
| [hard-names.md](hard-names.md) | Installed names of the videos and the recognition expected from each |
| [install.md](install.md) | The install script: command, reduced version, rerun, licence file, serving it over WebDAV |
| [share.md](share.md) | The demo network share in Docker: read-only WebDAV behind a login, start, stop, address and login |

## Status

- Selection done (#176): 11 movies, a 3-episode series, 51 tracks by 6 artists, 3 podcast feeds.
  Full library 2.92 GB, reduced version 286 MB.
- Install script done (#177): full and reduced versions, licence file ([install.md](install.md)).
  On the author's connection: reduced version in 64 s, full library in about 6 minutes.
- To do: the recognition tests that read the expected names (#272).
