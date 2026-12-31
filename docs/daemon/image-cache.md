# Daemon: image cache

Part of the [daemon documentation](README.md). Why it is built this way:
[ADR 0005, section 4](../adr/0005-data-storage-and-image-cache.md#4-image-cache).

Posters and backdrops are downloaded once, kept on disk next to the database, and served by the
daemon. The clients never call TMDB, so the library shows with its images without internet. The
metadata itself is in the [database](database.md) (see [enrichment.md](enrichment.md)).

## How it works

1. **Link.** When the [enrichment](enrichment.md) stores a movie, a series or a season, each TMDB
   image it gives becomes a row of the `image` table ([data model](data-model.md)), keyed by its URL
   at the original size. The item keeps the row id (`poster_image_id`, `backdrop_image_id`). The same
   URL is one row, whatever the number of items that use it.
2. **Download.** When the enrichment of a run is `done`, the daemon fetches the two sizes TMDB offers
   for each row that misses a file: `w185` (thumbnail, for lists) and `w780` (large, for detail
   screens). Nothing is resized in the daemon. A file is named after the SHA-256 of its URL plus its
   extension, and is written to a temporary name first, so a half written file is never served. A
   file already on disk is not downloaded again, until it is 150 days old
   ([below](#how-long-tmdb-images-are-kept)).
3. **Serve.** `GET /images/{id}?size=thumb|large` sends the file and marks the image used
   (`last_used_at`).
4. **Evict.** Above the cap, the least recently used images lose their files (see below).

Covers embedded in audio files enter the same table, keyed `embedded:<sha256 of the bytes>.<jpg|png>`:
the index writes their file once, stored as found for both sizes, and the downloads skip them
([music.md](music.md#covers)).

Downloads run one after the other in a worker thread; the rows are written on the event loop thread,
like the rest of the library, and so is the route, which updates `last_used_at` (an `async` route).
A download never runs inside a request. Each body is streamed to a `.part` file of its own (a unique
name) that is renamed once complete and removed in every other case, so a partial file is never
served nor left behind.

The downloads and the eviction work on the whole `image` table, not on the images of one source, so
only one enrichment runs them at a time (an `asyncio.Lock` in `app.py`). When two sources are indexed
together, the second one waits (its enrichment state stays `running`), then finds the files the first one fetched. Without it, two runs
fetched the same images at once and, on Windows, both failed on renaming the same file.

## Folder

`cache/images/` in the daemon data folder, the folder of `MEDIAD_DB` (default
`~/.mediad/cache/images/`). It is created at startup, by `python -m mediad` and by the packaged
executable alike. With an in-memory database (tests only), no image is kept.

## Route

`GET /images/{image_id}?size=thumb|large`, any token (local or device):

- `200` with the file, its type from the extension (`image/jpeg`), and
  `Cache-Control: private, max-age=31536000, immutable`: the content of an id never changes.
- `404` `not_found` when the image was never fetched, was evicted, or the id is unknown, and when the active
  child profile may see nothing that uses it ([profiles.md](profiles.md#what-a-child-profile-sees)). The UI then
  shows a neutral placeholder with the title (desktop: #115), never a broken image.
- `422` when `size` is missing or is another word.

Clients do not build these URLs: the catalogue answers carry them ([api.md](api.md)), `poster` as a
thumbnail in lists, `poster_large` and `backdrop` in the details. Only a file name written by the
cache itself (64 hexadecimal characters and an extension) is ever opened, inside `cache/images/`:
the id is an integer and the size one of two words, so no request can read another file.

## Cap and eviction

- The cap is `MEDIAD_IMAGE_CACHE_MB` (default `500`, in MB of 1,048,576 bytes;
  [configuration.md](configuration.md)). The size of the files of each image is in `image.bytes`.
- After the downloads of a run and at startup (the cap may have been lowered), while the cache is
  above the cap, the image with the oldest `last_used_at` loses its files. Its row stays, with empty
  file columns and `bytes = 0`, so the items keep pointing to it and it answers `404`.
- An evicted image comes back at the next run once it was asked again (a `404` also marks it used).
  The downloads go from the most recently used image to the oldest, and stop when the cache is full
  and holds nothing older: an image nobody asked for is not fetched only to be evicted again.

## How long TMDB images are kept

The TMDB terms forbid keeping their data, images included, more than 6 months
([ADR 0011](../adr/0011-keeping-tmdb-data-6-months-at-most.md)).

- `image.fetched_at` is the time of the run that downloaded the files of a row (`NULL` while it has
  none). Files from before migration `0014` are dated 2026-10-19, the start of the project.
- **Refresh**: a download run fetches again both sizes of each image older than **150 days**, like a
  missing one: the new file replaces the old one, and `fetched_at` moves on. A size the host no longer
  gives loses its old file, so no file stays that no row knows of. The
  [daily check](enrichment.md#how-long-tmdb-data-is-kept) starts a run in each source whose movies,
  series or seasons point to such an image, even when their details are not due: an image the host
  did not give back with its film is asked again every day.
- **Deletion after 180 days**: the daily check deletes the files of each image not refreshed in time,
  as an eviction does: the row stays without files, so the items keep pointing to it and it answers
  `404`. The same check then asks for it again, every day until the host answers.
- Only TMDB images are dated and deleted (their URL starts with `https://image.tmdb.org/`): a cover
  read from an audio file and a poster given by an extension are not TMDB's and never expire.

## Failures

- The posters given by extensions (of their videos, `#463`, or as metadata, `#465`) have one size,
  stored for both. Before asking, the daemon checks that every address of the host is public, since
  it fetches them outside the sandbox of the extension (`shortcut:` the request resolves the name
  again). Such a host that fails is skipped for the run; the others are still asked.
- A TMDB host that cannot be reached, times out or answers `5xx` stops the downloads of the run: one
  warning in the log, the enrichment state says `unavailable`, and the rows without a file are
  tried again at the next run. The metadata of the run is kept.
- An image the host does not have (`404`, any other `4xx`) is skipped; its row stays without a file.
- An answer that is not an image is not kept: a type other than `image/*` (an HTML error page sent
  with a `200`), or a body above 5 MB (`MAX_IMAGE_BYTES`; a TMDB `w780` image is a few hundred KB),
  stopped while it streams. One warning; the row stays without a file and is tried at the next run.
- When TMDB itself is unavailable, no image is asked in that run.
- Browsing never calls a provider: the catalogue routes and `GET /images` answer from the database
  and the files. `daemon/tests/test_offline.py` checks this for no connection, a timeout, HTTP 500,
  a rejected token, malformed JSON, an answer of another shape and the image host down.

## Code and tests

- `mediad/library/images.py`: `link`, `download`, `evict`, `expire`, `file_for`.
- `mediad/migrations/0014_tmdb_fetched_at.sql`: `fetched_at`.
- `mediad/library/tmdb.py`: `image_url` and `image_sizes` (the TMDB URLs of each size).
- `mediad/migrations/0009_images.sql`: the `image` table; the file paths of `0007` become image rows.
- `mediad/api/catalogue.py`: the route and the image URLs of the catalogue answers.
- `daemon/tests/test_images.py`: two sizes stored, bytes served as downloaded, one row and one
  download per URL, `404` for a missing file, no read outside the folder, the folder next to the
  database, the migration, the eviction order, the rows that stay, an evicted image that comes back,
  the eviction at startup, the route on the event loop, a body that is not an image or is too large,
  a download cut halfway (no `.part` left), one size deleted while the other could not be, and two
  sources enriched at the same time. `daemon/tests/test_freshness.py`: an old image downloaded again,
  a size the host dropped, only TMDB images deleted after 180 days, old or deleted images asked every
  day with no film due, only by the source whose items point to them.

## Known limits

- shortcut: an image the host refuses (`404`), or that a full cache leaves out, stays due: its source
  gets an enrichment run at every daily check, which asks TMDB nothing more and the host at most for
  that image.
- shortcut: an image no item points to any more (the poster changed on TMDB, the item was
  deleted) keeps its row and its files until it is evicted; a cleanup can come with the corrections
  of #104.
- Only TMDB images, the posters given by extensions and embedded audio covers are cached for now. Cover Art Archive covers (#101) and
  podcast art (#127) come with their stories, through the same table. An evicted embedded cover stays
  missing until its audio file is read again (`shortcut:` in `library/images.py`).
- The cap counts the image files only, not the file system blocks they use; it can be exceeded by
  the images of the current run until the next eviction, which follows right after the downloads.
- A file being sent while it is evicted cannot be deleted on Windows: it stays until the next
  eviction (one warning). Each file column is emptied as its file goes, so when only the thumbnail
  could be deleted, the next download fetches the thumbnail again, and `bytes` keeps only the size of
  the file left, so the eviction does not delete more images than the cap needs.
- shortcut: a size the host refused (`404`, not an image, above 5 MB) keeps its column empty, so it
  is asked again at every run. Marking refused images in the table would stop that, at the cost of a
  migration.
- Images evicted while offline stay missing until the network is back.
