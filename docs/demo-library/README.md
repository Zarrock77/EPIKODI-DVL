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
| `media-demo/` (ignored by git) | Where the install script (#312) puts the library; `daemon/scripts/demo_webdav.py` serves this folder |

## Pages

| Page | Subject |
|---|---|
| [media.md](media.md) | What was chosen and why, sizes, how each licence was checked, what was left out |
| [manifest.md](manifest.md) | Format of the manifest, how to add or change an item |
| [hard-names.md](hard-names.md) | Installed names of the videos and the recognition expected from each |

## Status

- Selection done (#176): 11 movies, a 3-episode series, 51 tracks by 6 artists, 3 podcast feeds.
  Full library 2.92 GB, reduced version 286 MB.
- To do: the install script and the licence file (#312), the reduced version and its documented
  command (#313), the recognition tests that read the expected names (#272).
