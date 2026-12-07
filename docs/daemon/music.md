# Daemon: music recognition

Part of the [daemon documentation](README.md). Tables: [data-model.md](data-model.md) (`artist`,
`album`, `track`, `album_genre`). Code: `mediad/library/music.py`, written into the catalogue by
`mediad/library/catalogue.py`.

## How it works

1. **Index.** The index keeps audio files next to the videos, whatever the `content` of the source:
   `.mp3`, `.flac`, `.ogg`, `.opus`, `.m4a`, `.wav` (ADR 0003, section 9). A source that holds music
   is added as `mixed`; no `music` value was added ([indexing.md](indexing.md)).
2. **Tags.** During the walk, each new, changed or not yet catalogued audio file has its tags read:
   title, artist, album artist, album, track number, disc, year, genre, duration, and the embedded
   front cover. An unchanged file is not read again. The tags are read first, then the duration and
   the cover in passes of their own, so that a duration or a cover that cannot be read never loses
   the tags.
3. **Fallback.** The fields the tags miss are taken from the folder tree (rules below). A field
   neither of them gives stays `NULL`: nothing is guessed.
4. **Catalogue.** After the diff, each read file gets its `track` row: one `artist` row per name, one
   `album` per album artist and title (the album artist is the track artist when the tags name none),
   the genre on the album. A `locked` track is never overwritten (#104). A renamed file keeps its
   track row; a deleted one keeps it with its `media` marked `missing`, like a movie
   ([catalogue.md](catalogue.md)). An album left without tracks goes, then an artist with neither a
   track nor an album.

Music is stored only: browsing it comes with #116, MusicBrainz with #101.

## Tag reader

[tinytag](https://github.com/tinytag/tinytag) (MIT, pure Python) reads ID3v1 and ID3v2.2 to 2.4,
Vorbis comments (FLAC, Ogg Vorbis, Opus), MP4 `ilst` atoms and WAV, covers included, with no native
library to bundle. `mutagen` reads and writes more, but it is GPL-2.0-or-later, which does not fit a
repository that is "all rights reserved" and ships an executable.

- A track number written `3/12` is track 3; the total is not kept.
- Several artists: the first one is the track artist (ID3v2.4 and Vorbis comments can hold several
  values). The others are not stored yet.
- The year is the first four digits of the date (`2001-05-03` is 2001).
- A value out of range is unknown (`NULL`), never stored: a disc above 999, a track number above
  9999, a duration above a week (a broken Opus granule position can claim millions of years).
- A size written in the file is not trusted: a read never asks for more than the bytes left in the
  file (and at most 64 MB locally), so a 54-byte file declaring a 512 MB block costs 54 bytes.
- Names are kept as tagged: `Jahzzar` and the misspelt `Jahzar` stay two artists (the demo library
  case "artist misspelled on 3 tracks", see [the demo media](../demo-library/media.md)). Merging them
  is a correction (#104).

## WebDAV files

The tags are read through bounded `Range` requests of 64 KB, like the fingerprint
([indexing.md](indexing.md)), never by downloading the file:

- the tags may cost at most **1 MB** of requests, then the cover at most **4 MB** in all (the blocks
  already read are not asked again);
- ID3v2, FLAC and Ogg keep their tags at the start of the file. An MP4 file may keep its `moov` atom
  at the end: tinytag skips the media data and reads the end;
- past the budget, or when the share answers `200` (it ignores `Range`; the body is then never
  read), the file gets no tags and falls back on its folders. A long MP3 whose audio cannot be read
  frame by frame may reach the budget too;
- the duration of an Ogg or Opus file needs its last page: past the budget it stays unknown, the
  tags are kept.

## Covers

The first front cover found (else the first image) of an album becomes its cover, unless the album
has one or is `locked`. Only JPEG and PNG are kept, checked by their first bytes, at most 5 MB. The
bytes are stored as found, for both sizes, in the [image cache](image-cache.md): the file is written
by the walk, named after the SHA-256 of `embedded:<sha256 of the bytes>.<jpg|png>`, its image row
written by the catalogue. `GET /images/{id}` serves it like a TMDB image.

The file is written through a `.part` of its own (two sources indexed at the same time may find the
same cover). A cover that cannot be written (a full disk) is skipped: the track is catalogued
without it. At the end of each run, a cover that no image row took (a file with no album, a failed
run) is deleted, so every file of the cache counts in its cap.

## Folder tree rules

Applied to the path inside the source; each rule fills only the fields the tags left empty.

| What | Pattern | Gives |
|---|---|---|
| File name | `NN - Title`, `NN. Title`, `NN Title`, `D-NN Title` | track number, title (and disc) |
| File name, file at the source root | `Artist - Title` | artist, title |
| File name, anything else | `Title` | title |
| Folder of the file | `CD2`, `Disc 1`, `Disk 3` | disc; the album is then the folder above |
| Album folder | `Artist - Album (Year)` or `Artist - Album` | artist, album (and year) |
| Album folder | `Album (Year)` or `Album` | album (and year); the folder above is the artist |

Examples:

| Path | Artist | Album | Number | Title |
|---|---|---|---|---|
| `Björk/Homogenic/03 - Jóga.mp3` | Björk | Homogenic | 3 | Jóga |
| `Björk - Homogenic (1997)/04. Jóga.flac` | Björk | Homogenic, year 1997 | 4 | Jóga |
| `Artist/Album/CD2/07 Song.ogg` | Artist | Album, disc 2 | 7 | Song |
| `Misc/07 Song.mp3` | `NULL` | Misc | 7 | Song |
| `Artist - Title.mp3` | Artist | `NULL` | `NULL` | Title |

## Failures

A tag block that cannot be read (cut, broken, not audio) never stops the index: the file is
indexed with its folder tree. The log says `tags not read (.mp3): <error class>` at INFO, never
the path, which can hold a user's name.

A file that cannot be read **now** is another case: another program holds it without sharing or a
local read, seek or size check fails, or the share fails a `Range` request (network error, an answer
other than `206` or `200`, a `206` whose `Content-Range` or length is not the block asked for). A
file in a folder that the walk skipped is not read now either. Its track keeps the tags of the last
run (a new file gets one from its folder tree meanwhile), and it is read again at the next run, even
if it has not changed. The log says `index 3: an audio file cannot be
read now, kept for the next run` at INFO.

One file whose catalogue rows cannot be written (a value SQLite refuses, for example) never blocks
the others: each file is written in a savepoint of its own; that one is logged by its media id and
tried again at the next run ([catalogue.md](catalogue.md)).

## Tests

`uv run pytest tests/test_music.py tests/test_music_index.py`. The sample files are built by
`tests/audio_samples.py` with minimal valid headers, never committed: ID3v2.3 and 2.4 MP3, FLAC with
Vorbis comments and a PICTURE block, Ogg Opus, MP4 with `ilst` and `covr`. They cover no tags, some
tags, `3/12`, non-ASCII names, several artists, a broken tag block, PNG and JPEG covers, a fake
cover, the misspelt artist, the folder rules, a 50 MB remote file read with a few ranges, an MP4 with
its `moov` at the end, the budget, a share without ranges (whose body is never read), an Ogg file
past the budget, values out of range, a block size larger than the file, a file or a share that
cannot be read now and the rescan that follows, a file not read in one run whose folder is skipped
in the next, a `206` of another range, a file that cannot be catalogued, a cover that cannot
be saved, a cover no album takes, the same cover saved by several runs at once, renamed, changed and
deleted files, a locked track and the WebDAV path end to end.

## Known limits

- shortcut: an embedded cover has no host to fetch it from again: once evicted from the image cache
  it stays missing until its audio file changes or is renamed (`download` in `library/images.py`).
  The same happens, rarely, when two runs save the same cover and one drops it just before the
  other links it (`drop_unlinked`).
- Genres are only added to an album: a track retagged from `Rok` to `Rock` leaves the album with
  both until the album is rebuilt.
- An untagged file whose name starts with a number is read as a track number: `50 Cent - In da
  Club.mp3` gives track 50, title `Cent - In da Club`. Its tags, when it has some, win.
- The other artists of a track and the total number of tracks are not stored.
- The fallback reads only the patterns above; a deeper or unusual tree may give a wrong album (the
  folder of the file is taken as the album).
- No music route yet (#116).
