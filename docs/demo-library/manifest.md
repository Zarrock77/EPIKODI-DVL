# Manifest

`daemon/scripts/demo_library.toml` lists every item of the demo library. It is TOML, read with the
standard library (`tomllib`), by the install script (#312) and by the recognition tests (#272).

## Layout

A `schema` number (1), then three lists of tables: `[[video]]`, `[[track]]` and `[[podcast]]`.

### Fields shared by videos and tracks

| Field | Meaning |
|---|---|
| `id` | Stable identifier, lower case with hyphens |
| `title`, `year`, `author` (video) or `artist`, `album`, `number`, `disc` (track) | What the work is, for the licence file; `year`, `number` and `disc` are left out when unknown |
| `licence`, `licence_url` | Short name of the licence and its legal text |
| `licence_source` | The page where the licence was checked; for a track it may differ from `source` |
| `source` | Page of the downloaded file (archive item, download folder, album page) |
| `url` | Direct download link; a redirect to a mirror is fine |
| `size`, `sha256` | Size in bytes and SHA-256 of the downloaded file |
| `container`, `duration` | File extension and duration in seconds |
| `reduced` | `true` when the item is part of the reduced version (#313) |
| `install` | Path of the file once installed, relative to the library root, with `/` as separator |

### Video only

| Field | Meaning |
|---|---|
| `video`, `audio`, `subtitles` | Codec and size of the picture, one entry per audio track (codec and channels), language of each embedded subtitle track (`und` when unset) |
| `expect` | What the recognition must find in `install`: `kind` (`movie`, `episode` or `review`), then `title` and `year`, or `series`, `season`, `episode` and `title` |
| `hard` | Present on a name made hard on purpose: what makes it hard ([hard-names.md](hard-names.md)) |
| `[[video.extra]]` | Files installed next to the video (external subtitles): `what`, `url`, `size`, `sha256`, `install` |

### Track only

| Field | Meaning |
|---|---|
| `genre` | Genre of the album |
| `tags` | State of the tags inside the file: `complete`, `partial`, `wrong` or `none` |
| `tags_note` | What is missing or wrong, when `tags` is not `complete` |

### Podcast

`id`, `title`, `author`, `language`, `licence`, `licence_source`, `source` (the show's site),
`feed` (RSS address) and an optional `note`. A podcast has no file and no checksum.

## Rules

- No media file in the repository: only links and checksums.
- A licence is checked at its source, never copied from an archive's metadata or from a list
  ([media.md](media.md#how-the-licences-were-checked)).
- `sha256` and `size` come from downloading the file once; the install script refuses a file that
  differs.
- Installed names must be valid on Windows and Linux: none of `< > : " \ | ? *`, no name ending
  with a space or a dot, and no two items with the same `install`.

## Add or change an item

1. Check the licence at the rights holder's page and note that page in `licence_source`.
2. Download the file once, compute its size and SHA-256, read its codecs (and its tags for a track).
3. Add the table to the manifest. For a video, write `install` and `expect`, and `hard` if the name
   is made hard on purpose.
4. Update the tables of [media.md](media.md) and, for a video, [hard-names.md](hard-names.md).
