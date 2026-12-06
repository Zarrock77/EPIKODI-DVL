# Daemon: external subtitle files

Part of the [daemon documentation](README.md). Code: `mediad/library/subtitles.py`, the route in
`mediad/api/catalogue.py`. Table: `subtitle` ([data-model.md](data-model.md)).

A `.srt`, `.vtt` or `.ass` file next to a video is offered to the player as a subtitle track. The
player plays the video through the daemon's [stream route](streaming.md), so the subtitle file comes
from the daemon too: a client never reads the share or builds a path itself (ADR 0002). Subtitles
inside the video file are not handled here: the player reports them as tracks
([control-api.md](control-api.md)).

## Which video a file belongs to

The file belongs to the video **of its folder** whose name it starts with, letter case aside. The
parts between the two names, separated by dots, describe the file:

| File next to `Tears of Steel (2012).mkv` | `language` | `forced` | `hearing_impaired` |
|---|---|---|---|
| `Tears of Steel (2012).srt` | `null` | no | no |
| `Tears of Steel (2012).en.srt` | `en` | no | no |
| `Tears of Steel (2012).fre.vtt` | `fre` | no | no |
| `Tears of Steel (2012).fr.forced.srt` | `fr` | yes | no |
| `Tears of Steel (2012).en.sdh.ass` | `en` | no | yes |
| `Tears of Steel (2012).hi.srt` | `hi` (Hindi) | no | no |
| `Other film.en.srt`, or the right name in another folder | not listed | | |

- A part of 2 or 3 letters is the language, kept as written, in lower case (`en`, `fre`): the client
  turns the code into a language name.
- `forced` marks a file holding only the lines spoken in another language than the audio; `sdh`
  and `cc` mark a file for the deaf and hard of hearing. `hi` is not such a flag: it is the code of
  Hindi. Any other part (`director`) is ignored.
- When several videos fit (`Show.mkv` and `Show.Extended.mkv`), the longest name wins.

## When the links are made

Each [index run](indexing.md) keeps the subtitle files the walk saw and links them to the present
videos of the source, in the same pass as the videos:

- only the differences are written, so a link keeps its id from one run to the next;
- a link whose subtitle file is gone, or whose video is gone or renamed, is removed: a renamed video
  keeps its subtitles only when they are renamed with it;
- a subtitle file without its video is not listed;
- a file above 5 MB (`MAX_SUBTITLE_BYTES`) is not listed either: the player reads a subtitle file whole
  into memory, and a real one is well under 1 MB;
- when the walk skipped folders, the links of those folders are kept, their files were not seen.

Only the path is stored. The language and the flags are read from the file name when the API
answers, so a change of these rules applies without a new index.

## API

`GET /media/{media_id}/subtitles` (local or device token) lists the subtitle files of a present video,
by language (files without one last), then by file name. `404` `not_found` for an unknown or missing
video. Each item:

| Field | Meaning |
|---|---|
| `id` | The link, stable across index runs |
| `language` | The code written in the file name (`en`, `fre`), `null` when there is none |
| `forced`, `hearing_impaired` | The flags above |
| `format` | `srt`, `vtt` or `ass` |
| `file_name` | The name of the file, for a client that has nothing better to show |
| `url` | The daemon route that streams the file (`/sources/{id}/stream?path=...`), with the same token rule as `stream_url` |

## Tests

`uv run pytest tests/test_subtitles.py`: the names of the table above, files that belong to no
video, the longest name, links kept, removed and kept through an incomplete walk, a renamed video,
and the route on a local folder (list, stream of the file, a file added later, a file too large,
`404`, token).

## Known limits

- shortcut: a part of 2 or 3 letters is taken for a language code without checking it against ISO
  639, so `Movie.abc.srt` reads as the language `abc`.
- Only the folder of the video is searched: a `Subs/` sub folder is not.
- The file is served as it is: its text encoding is not checked or converted, the player reads it.
- The size is the one the share gives during the index: a share that gives none, or a file that grew
  since, is not stopped by the 5 MB limit.
