# Daemon: catalogue

Part of the [daemon documentation](README.md). Code: `daemon/mediad/library/catalogue.py`; tables:
[data-model.md](data-model.md); recognition rules: [recognition.md](recognition.md).

The catalogue says what each indexed file is: a movie, or an episode of a season of a series. A file
(`media`) and what it is are stored apart (ADR 0005), so a wrong recognition is fixed without
touching the file, and a renamed file keeps its rows.

## When it runs

At the end of each index run (`POST /sources/{id}/index`, see [indexing.md](indexing.md)),
`update_catalogue` recognises the files of the source whose path is not the one they were last
recognised from (`media.recognized_path`): new files and renamed ones. An unchanged file is never
recognised again, so a second scan writes nothing. A `missing` file keeps its rows.

## What it writes

| Recognition | Rows |
|---|---|
| movie | one `movie` row for the file (title, `sort_title`, year) |
| episode | the `series` with the same `sort_title` and year (a series without a year takes the first year it meets, so `Doctor Who` 1963 and 2005 stay apart), created when missing; its `season` (season 1 when the name gives none); one `episode` row for the file (number, episode title) |
| unknown | no catalogue row; `media.to_review = 1`. A path the stream route refuses (a backslash, a control character) is `unknown` too: it could not be played |

- `sort_title` is the title in lower case without a leading article (`The`, `A`, `An`, `Le`, `La`,
  `Les`, `Un`, `Une`, `L'`): `The Office` and `the.office` are one series.
- A file that changes kind (renamed from an episode to a movie) moves; a season left without
  episodes is deleted, then a series left without seasons, unless the series is locked.
- A `movie` or `episode` row with `locked = 1` is a user correction (#104): the file is never
  recognised again over it.
- `GET /sources/{id}/index` returns `to_review`, the number of files of the source to review.
- The rows are read through `/movies`, `/series`, `/seasons/{id}/episodes` and `/media` ([api.md](api.md)).
- A double episode keeps its last number in `episode.last_number`.

## Tests

`uv run pytest tests/test_catalogue.py`: movies, episodes grouped under one series and season, a file
to review, a second scan that changes nothing, a renamed file, a file that changes kind, a locked row,
a missing file, specials and double episodes, series of different years, the sort title and the
`to_review` count of the index route. `tests/test_catalogue_api.py`: the routes (pagination bounds,
sort and order, empty library, `404`, tokens, one page of 1000 movies).

## Known limits

- A series corrected by the user (title changed and locked) is not found again by its recognised
  title: a new episode of it creates a second series until #104 keeps an alias.
- Two series with the same title and no year are one series.
