# Daemon: metadata enrichment (TMDB)

Part of the [daemon documentation](README.md).

After each index run, the daemon asks TheMovieDB (TMDB) for the details of the movies and series it
recognised, and stores them in the [database](database.md): synopsis, runtime, genres, main cast,
rating, age rating, and the poster and backdrop, whose files go to the [image cache](image-cache.md).
Nobody has to ask for it, and a client never waits for TMDB.

## Provider and key

- **Provider**: [TMDB](https://www.themoviedb.org/), API version 3, read with an "API Read Access
  Token" (the long v4 token).
- **Token**: the `TMDB_READ_TOKEN` environment variable ([configuration.md](configuration.md)), else the
  token of the project shipped in the executable of the Windows and Linux packages
  ([ADR 0010](../adr/0010-shipping-a-tmdb-token.md)). Neither is ever in the repository:
  `daemon/.env.example` documents the variable and the real `.env` is ignored by git; the shipped
  token comes from a GitHub secret at build time ([packages](../ci/packaging.md#the-tmdb-token)).
  The token is sent in the `Authorization` header, never in a URL, and is never written to the log
  or to an error message.
- **Language**: `MEDIAD_TMDB_LANGUAGE` (default `en-US`, for example `fr-FR`) is the language of the
  texts and genres. Its region (`US`, `FR`) picks the age rating; when TMDB has none for that
  country, the United States one is used.
- **Without a token** (a run from the sources without the variable, or an executable built without
  the secret) nothing is asked: the library works with the names read from the files, and the
  enrichment state says `no_token`.

## Attribution

The TMDB terms require the notice "This product uses the TMDB API but is not endorsed or certified
by TMDB." (`ATTRIBUTION` in `mediad/library/tmdb.py`) wherever TMDB data is shown. The API returns it
in an `attribution` field next to the data: on `GET /movies/{id}` and `GET /series/{id}` when the
item was found on TMDB, and on a page of `GET /movies`, `GET /series`, `GET /continue-watching` or of
episodes when one of its items carries TMDB data. It is `null` otherwise. A screen that shows TMDB data displays this text (see [api.md](api.md)).

## When an item is asked

The job runs at the end of an index run (`POST /sources/{id}/index`), in the background, for the
source just indexed. Each catalogue row has a `match`:

| `match` | Meaning | Asked again? |
|---|---|---|
| `NULL` | Not asked yet | Yes, at the next run |
| `auto` | Found on TMDB | No |
| `none` | TMDB has nothing for this title | No, unless the file is renamed to another title, or corrected by the user (#104) |
| `manual` | Corrected by the user (#104) | No |

- A movie whose file is renamed to another title or year goes back to `NULL`. A rename that keeps
  the title and the year changes nothing.
- A `locked` row (a user correction) is never written, even when its `match` is `NULL`.
- Movies are asked once per distinct title and year: two files of the same movie make one lookup.
- Series are asked once each. Then each season of a found series is asked in **one call**, which
  gives all its episodes (never one call per episode). A season is asked again only when an
  episode is added to it. An episode TMDB does not know (a special, a wrong number) keeps the title
  read from its file name.

The search keeps the first result when the file name gave no year. With a year it takes the first
result of that year, else of the year before or after (release dates differ by country), and
otherwise nothing: a result of another year is a remake or another film, and a wrong match would be
kept for good. A result or a details answer without its id is skipped.

Calls go one after the other: a search, then the details (with the credits and the age ratings in
the same call) for a movie or a series, and one call per season.

## Failures

A `429` (rate limited) whose `Retry-After` is at most 10 seconds is waited once and retried. When
TMDB cannot be reached, times out (10 seconds) or answers another error, the job stops asking for
this run: the items asked so far are kept, the others stay `NULL` and are asked at the next index
run. An answer that misses an expected field (malformed JSON, another shape) counts the same. The
index result is never lost, and nothing crashes: one warning in the log, no traceback, and the state
says `unavailable`. The library keeps showing what is stored, with the images already cached
([image-cache.md](image-cache.md#failures)).

An answer that cannot be read counts as such a failure, not as "not found" (which is never asked
again): a search whose results all miss their `id`, or a details answer missing a field the job
reads. A search that mixes unreadable and good results keeps the good ones.

## Progress

`GET /sources/{id}/index` (and the answer of `POST`) holds an `enrichment` object next to the index
progress:

```json
"enrichment": {"state": "done", "matched": 5, "not_found": 2, "left": 0}
```

`matched` and `not_found` count the lookups of the last run, `left` the lookups still to do.

| `state` | Meaning |
|---|---|
| `idle` | No run since the daemon started |
| `running` | TMDB is being asked, or the [images](image-cache.md) are being downloaded: the state leaves `running` only once both are over, so a client that reads the library again then finds the posters |
| `done` | Everything was asked, and the images fetched |
| `no_token` | No token is set. Also given before any run since the daemon started, with the lookups that wait in `left`: the missing token is known without a run |
| `unavailable` | TMDB or its image host stopped answering: the next run takes the rest |
| `failed` | An unexpected error, with its traceback in the log |

A source indexed again while its enrichment runs gets one more run right after it. While an index
runs, `enrichment` is still the one of the run before. The desktop app writes this state on its
[sources page](../desktop/sources.md), which can also start a new run.

## Stored data

The columns are in the [data model](data-model.md): `overview`, `runtime_ms`, `age_rating`,
`rating`, `tmdb_id`, `poster_image_id`, `backdrop_image_id` and `match` on `movie` and `series`;
`title`, `overview`, `poster_image_id` and `match` on `season`; `overview`, `air_date` and `tmdb_id` on `episode`;
the `genre`, `movie_genre`, `series_genre`, `movie_cast` and `series_cast` tables. Titles read from
the file names are kept for movies and series (they decide how the library is sorted and grouped);
episodes take the TMDB title.

Age ratings are stored as an age of the data model (`0`, `10`, `12`, `16`, `18`): a certification
that is an age rounds up to the next one (`6` gives `10`), and the named ones are mapped (`PG-13` is
`12`, `R` and `TV-14` are `16`, `NC-17` and `TV-MA` are `18`). Anything else is unknown (`NULL`).

## Code and tests

- `mediad/library/tmdb.py`: `Tmdb` (search, movie, series and season details) and `age_rating`.
- `mediad/library/enrich.py`: what is pending, the run, and the writes (one short transaction per
  item, on the event loop thread like the index).
- `mediad/api/app.py`: starts the run after an index run and keeps its progress.
- `daemon/tests/test_enrich.py`, with the fake TMDB of `daemon/tests/tmdb_mock.py`: several results
  (the year decides), not found, TMDB down, the token never in a URL nor in the log, a series with two
  seasons, an unknown episode, an unknown series, the number of calls, a second run that asks
  nothing, a file added later, a locked row, the missing token still told after a restart, the token
  sent to TMDB (the variable, else the one of the executable, else none), and the metadata in the API.
  `test_config.py` checks which token the settings keep. `test_images.py` checks that the run lasts
  until its images are there.

## Known limits

- No retry inside a run beyond one short `429` wait, and no rate limiting beyond calls one after the
  other: the next index run asks what is left.
- shortcut: `none` is never asked again on its own, even if TMDB adds the title later: only a rename
  to another title, or a user correction (#104), asks again.
- The state is in memory: after a restart, an `unavailable` or `failed` run is `idle` again, and the
  lookups it left are only asked at the next index run.
- `episode.age_rating` is not filled: TMDB gives none per episode, so an episode inherits its series.
