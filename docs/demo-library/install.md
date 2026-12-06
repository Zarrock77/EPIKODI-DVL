# Install the demo library

`daemon/scripts/install_demo_library.py` downloads the media of the [manifest](manifest.md) and
installs them under their planned names ([hard-names.md](hard-names.md)), ready to scan. It uses
the Python standard library only and runs on Windows and Linux (only Windows was checked).

## Run it

From `daemon/`:

| Command | Installs | Size | Time measured |
|---|---|---|---|
| `uv run python scripts/install_demo_library.py --reduced` | 3 videos (Coffee Run, Wing It!, the Matroska sample), the 3 Caminandes episodes, 5 tracks | 286 MB | about 1 minute |
| `uv run python scripts/install_demo_library.py` | everything: 16 videos, 2 external subtitles, 51 tracks | 2.92 GB | about 6 minutes, plus a retry (below) |

The files go to `daemon/media-demo/`, which git ignores; `--target <folder>` chooses another one.
The script first prints the size of the selection and of the full library, then one line per file
downloaded, then a summary.

## How it works

- For each file: if the installed file already has the size and SHA-256 of the manifest, it is
  skipped. Otherwise it is downloaded to `<name>.part`, checked, then renamed to its `install` path.
  A second run therefore downloads nothing, and a partial or damaged file is downloaded again.
- A download with the wrong size or checksum is reported and deleted: it is never installed. The
  download stops as soon as it passes the size of the manifest, and a redirect to a non-https URL
  is refused. A download that fails half way deletes its `.part`.
- Before anything is downloaded, the `install` path is checked against the naming rules of the
  [manifest](manifest.md) (relative, `/` only, no `..`, no `< > : " \ | ? *`, no name ending with a
  space or a dot) and must stay inside the target; the test of the real manifest checks every one.
- A failed item (network, checksum, disk) does not stop the others. The summary names the failed
  items and the exit code is 1; running the command again retries only them.
- The external subtitles of a video follow its `reduced` value.
- `LICENCES.md` is written in the target on every run that leaves at least one file installed (a
  first run with no network writes none, so the WebDAV demo server still creates its empty files):
  title, author, licence (with its link), the page where it was checked and the source of every
  installed item, then the podcast feeds. Podcasts are feeds, not files: they are only listed,
  subscribing to them is #127.

## Serve it over WebDAV

`daemon/scripts/demo_webdav.py` serves `daemon/media-demo/` on `http://127.0.0.1:8080/media`.
Without an installed library it fills that folder with empty files that can be listed and
recognised but not played. When the folder holds `LICENCES.md` (the installed library), it creates
none of them and serves the real media as they are, so the library plays. Empty files created by an
earlier run stay in the folder: delete `daemon/media-demo/` before installing to get the library alone.

To serve it behind a login, like a NAS, use the [demo network share](share.md) in Docker.

## Test it

`daemon/tests/test_install_demo_library.py` runs offline, with downloads served from memory, in
the daemon CI job: right and wrong checksum, second run, partial and damaged files, renaming,
licence file, reduced selection, a failure that does not stop the others and the exit code. It also
checks that the real manifest has every field the script reads and no two items with the same
installed name.

## Known limits

- An interrupted download starts again from the beginning (no resume of the `.part` file).
- Files are downloaded one at a time. A read that stalls for 60 s fails the item: on the first full
  install, Sintel (1.18 GB) failed this way and the second run installed it.
