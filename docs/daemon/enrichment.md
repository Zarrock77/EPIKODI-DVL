# Daemon: metadata enrichment (TMDB)

Part of the [daemon documentation](README.md).

After each index run, the daemon asks TheMovieDB (TMDB) for the details of the movies and series it
recognised, and stores them in the [database](database.md): synopsis, runtime, genres, main cast,
rating, age rating, and the poster and backdrop, whose files go to the [image cache](image-cache.md).
A title TMDB does not know is then asked to the [metadata extensions](#metadata-extensions). Nobody
has to ask for it, and a client never waits for it. TMDB data is refreshed before it is 6 months old,
and deleted if it could not be ([how long it is kept](#how-long-tmdb-data-is-kept)).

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
  the secret) TMDB is not asked: the library works with the names read from the files, and the
  enrichment state says `no_token`. The metadata extensions are still asked, if there are some.

## Attribution

The TMDB terms (section 3) require their logo and the notice "This product uses TMDB and the TMDB
APIs but is not endorsed, certified, or otherwise approved by TMDB." (`ATTRIBUTION` in
`mediad/library/tmdb.py`). Their FAQ gives a shorter wording, "This product uses the TMDB API but is
not endorsed or certified by TMDB.", which DVL used until #518: the group keeps the one of the terms,
the agreement it accepted. The API returns it in an `attribution` field next to the data: on
`GET /movies/{id}` and `GET /series/{id}` when the item was found on TMDB, and on a page of
`GET /movies`, `GET /series`, `GET /continue-watching` or of episodes when one of its items carries
TMDB data. An item completed by an extension has the notice of that extension instead, on its own route
only: a page does not give it. `attribution` is `null` otherwise. A screen that shows the data displays
this text (see [api.md](api.md)). The logo, with the same notice, is in the « Credits » section of the desktop
settings, as the FAQ asks ([settings](../desktop/settings.md#sections)).

## When an item is asked

The job runs at the end of an index run (`POST /sources/{id}/index`), in the background, for the
source just indexed, and when the [daily check](#how-long-tmdb-data-is-kept) finds work in a source.
Each catalogue row has a `match`:

| `match` | Meaning | Asked again? |
|---|---|---|
| `NULL` | Not asked yet | Yes, at the next run |
| `auto` | Found on TMDB, or by a metadata extension | By its TMDB id once its data is 150 days old; never when an extension gave it |
| `none` | Neither TMDB nor an extension knows this title | When the file is renamed to another title, corrected by the user (#104), when a [metadata extension](#metadata-extensions) that was not asked starts, or 180 days later |
| `manual` | Corrected by the user (#104) | By its TMDB id once its data is 150 days old |

- A movie whose file is renamed to another title or year goes back to `NULL`. A rename that keeps
  the title and the year changes nothing.
- A `locked` row (a user correction) is never searched, even when its `match` is `NULL`. A refresh
  only changes its TMDB details, never its title, year or TMDB id.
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

## Metadata extensions

When TMDB finds nothing, the run asks the installed extensions of type `metadata` that hold
`library.write`, one after the other, the oldest install first, until one gives a good candidate
(#465). They answer `metadata.search` ([API reference](../extensions/api-reference.md#metadatasearch)).

```mermaid
flowchart TD
  accTitle: Who is asked for a title
  accDescr: TMDB is asked first when there is a token. A title it does not know goes to each metadata extension in turn. The item keeps the notice of the one that knew it. A title no one knows is marked none, or stays pending when TMDB was not asked.
  title["Pending title"] --> token{"TMDB token?"}
  token -->|yes| tmdb{"TMDB knows it?"}
  tmdb -->|yes| found["auto<br/>notice of TMDB"]
  tmdb -->|no| next{"An extension has<br/>a good candidate?"}
  token -->|no| next
  next -->|yes| given["auto<br/>notice of the extension"]
  next -->|"no, TMDB was asked"| none["none"]
  next -->|"no, without a token"| pending["still pending"]
```

- **Chosen candidate**: the first one that passes the year rule of TMDB above (`of_year` in
  `tmdb.py`, shared by both).
- **Checked by the daemon**: each field, its length and its range, and a `poster` in `https` on a host
  the extension holds as `network:<host>`. A wrong candidate is skipped and logged, without its values.
- **Never overwritten**: an item TMDB knows, an item already completed, and a `locked` one. A series
  completed by an extension has no details for its seasons and episodes.
- **Stored**: the same columns as for TMDB, without a `tmdb_id`, plus `metadata_extension` (the id of
  the extension) and `attribution` (its notice, or "Information given by the extension NAME." when it
  gives none). Both stay when the extension is removed, like the data.
- **Poster**: one size, stored for both, never fetched from a private address
  ([image-cache.md](image-cache.md#failures)).
- **An extension that is stopped or fails** is skipped, and the run goes on. It is marked
  (`extension.titles_missed`), as a newly installed one is: when it starts, every `none` goes back to
  `NULL` and all the sources are enriched again, one after the other, without an index run. TMDB is then
  asked again too, before the extension.
- **An extension that starts during a search**, installed or started again, may know the title being
  searched, which its start did not bring back: the search then asks every extension once more before
  it marks the title `none`.
- **Without a TMDB token**, what no extension knows stays `NULL` rather than `none`, since TMDB may
  know it once there is a token. These titles are asked to the extensions again at every index run.
- **When TMDB is down**, or refuses the token, the run stops and no extension is asked: the title waits
  for the next run, and TMDB is asked first again.
- **Kept**: the 6 months of the TMDB terms are not about these details. They have no `fetched_at`, and are
  neither refreshed nor deleted; the same goes for their poster.

## How long TMDB data is kept

The TMDB terms forbid keeping their data more than 6 months. The decision and its reasons are in
[ADR 0011](../adr/0011-keeping-tmdb-data-6-months-at-most.md); the limits are in
`mediad/library/freshness.py`.

- **Dates**: each movie, series and season row has a `fetched_at` (ISO 8601 UTC), the time of the run
  that last asked TMDB for it, found or not. Episodes follow their season. Images have their own
  ([image cache](image-cache.md#how-long-tmdb-images-are-kept)). Data from before migration `0014`
  is dated 2026-10-19, the start of the project, never later than its real date.
- **Daily check**: at startup, then every 24 hours while the daemon runs, it first deletes what is
  too old, then starts an enrichment run in each source that holds data fetched more than **150 days**
  ago, items still to ask (a run that stopped, a deletion), or TMDB images of its movies, series and
  seasons downloaded more than 150 days ago or deleted (a host that did not answer). A source being
  indexed is skipped: its index starts its own run. So is the source of an extension: TMDB is never
  asked for its videos. Without a token only the deletion happens.
- **Refresh**: a found movie or series (`auto`, `manual`) is asked by its TMDB id, one call and no
  search, so a refresh never changes the match. Each season is asked again in one call. The run then
  downloads both sizes of each image again. A row renamed or corrected during the call is left as
  it is. When TMDB no longer has the id, the data stays until it expires.
- **Deletion after 180 days** (shorter than any 6 months), also without internet or token: the
  details, genres and cast go, and the genre names no movie, series or album uses any more. An
  unlocked movie or series goes back to `match` `NULL` and loses its TMDB id: the next run searches it
  again by its title. A correction keeps its title, year, TMDB id and `match`, and the next run
  refreshes it by that id. Seasons lose their title, synopsis and poster, and their episodes take
  back the title of their file name. The image files go too.
- **Kept**: titles and years read from the files, playback progress, profiles, sources, and what an
  extension gave. A season or an episode that TMDB no longer lists loses its TMDB data at once.

After a deletion the library shows the names of the files and the gradient posters; without an age
rating, a film is hidden from child profiles ([profiles](profiles.md#what-a-child-profile-sees)).

## Failures

A `429` (rate limited) whose `Retry-After` is at most 10 seconds is waited once and retried. When
TMDB cannot be reached, times out (10 seconds) or answers another error, the job stops asking for
this run: the items asked so far are kept, the others stay `NULL` and are asked at the next run (an
index, the next startup or the daily check). An answer that misses an expected field (malformed
JSON, another shape) counts the same. The index result is never lost, and nothing crashes: one
warning in the log, no traceback, and the state says `unavailable`. The library keeps showing what
is stored, with the images already cached ([image-cache.md](image-cache.md#failures)).

A `401` is told apart (#519): TMDB refused the token, because it was blocked or copied badly, not
because the network failed. The run stops the same way, and asks no image, but the state says
`token_refused` and the warning says that a newer DVL (with a new shipped token,
[ADR 0010](../adr/0010-shipping-a-tmdb-token.md)) or a valid `TMDB_READ_TOKEN` is needed, never the
token itself. What is stored is kept; the next run with a good token takes the rest.

An answer that cannot be read counts as such a failure, not as "not found" (which is not asked again
before it expires): a search whose results all miss their `id`, or a details answer missing a field
the job reads. A search that mixes unreadable and good results keeps the good ones.

## Progress

`GET /sources/{id}/index` (and the answer of `POST`) holds an `enrichment` object next to the index
progress:

```json
"enrichment": {"state": "done", "matched": 5, "not_found": 2, "left": 0}
```

`matched` (on TMDB or by an extension) and `not_found` count the lookups of the last run (a refresh
whose id TMDB no longer has counts as not found), `left` the lookups still to do, refreshes included.

| `state` | Meaning |
|---|---|
| `idle` | No run since the daemon started |
| `running` | TMDB or the extensions are being asked, or the [images](image-cache.md) are being downloaded: the state leaves `running` only once both are over, so a client that reads the library again then finds the posters |
| `done` | Everything was asked, and the images fetched |
| `no_token` | No token is set: `matched` counts what the extensions found, `left` what waits for TMDB. Also given before any run since the daemon started, with the lookups that wait in `left`: the missing token is known without a run |
| `token_refused` | TMDB refused the token (`401`): blocked or wrong. The next run with a good token takes the rest |
| `unavailable` | TMDB or its image host stopped answering: the next run takes the rest |
| `failed` | An unexpected error, with its traceback in the log |

A source indexed again while its enrichment runs gets one more run right after it. While an index
runs, `enrichment` is still the one of the run before. The desktop app writes this state on its
[sources page](../desktop/sources.md), which can also start a new run.

## Stored data

The columns are in the [data model](data-model.md): `overview`, `runtime_ms`, `age_rating`,
`rating`, `tmdb_id`, `metadata_extension`, `attribution`, `poster_image_id`, `backdrop_image_id`, `match`
and `fetched_at` on `movie` and `series`; `title`, `overview`, `poster_image_id`, `match` and `fetched_at`
on `season`; `overview`, `air_date` and `tmdb_id` on `episode`;
the `genre`, `movie_genre`, `series_genre`, `movie_cast` and `series_cast` tables. Titles read from
the file names are kept for movies and series (they decide how the library is sorted and grouped);
episodes take the TMDB title.

Age ratings are stored as an age of the data model (`0`, `10`, `12`, `16`, `18`): a certification
that is an age rounds up to the next one (`6` gives `10`), and the named ones are mapped (`PG-13` is
`12`, `R` and `TV-14` are `16`, `NC-17` and `TV-MA` are `18`). Anything else is unknown (`NULL`).

## Code and tests

- `mediad/library/tmdb.py`: `Tmdb` (search, movie, series and season details), `of_year` and `age_rating`.
- `mediad/library/extension_metadata.py`: who is asked, the checks of a candidate, the titles missed.
- `mediad/library/enrich.py`: what is pending or old, the run, the writes (one short transaction per
  item, on the event loop thread like the index), and `expire`.
- `mediad/library/freshness.py`: the 150 and 180 days, the daily interval, the form of the dates.
- `mediad/api/app.py`: starts the run after an index run, at the daily check (`keep_fresh`, from the
  lifespan), or when an extension that missed titles starts, and keeps its progress. `create_app` takes
  the wall clock (`wall_clock`) the tests replace.
- `daemon/tests/test_freshness.py`, with a fake clock: what is due, a refresh by id without a scan
  (no search, the images again, an episode TMDB dropped), a correction refreshed, and deleted with its
  title and TMDB id kept, TMDB unreachable until the deletion and the data back afterwards, the
  deletion without a token, the progress kept, a genre an album uses, the image refresh and deletion,
  old images asked every day while their image host is down, only in their own source, the details and
  the poster of an extension kept, the videos of an extension never asked to TMDB, and migration `0014`.
- `daemon/tests/test_enrich.py`, with the fake TMDB of `daemon/tests/tmdb_mock.py`: several results
  (the year decides), not found, TMDB down, the token never in a URL nor in the log, a series with two
  seasons, an unknown episode, an unknown series, the number of calls, a second run that asks
  nothing, a file added later, a locked row, the missing token still told after a restart, the token
  sent to TMDB (the variable, else the one of the executable, else none), a refused token (its own
  state, one warning without the token, a good token taking the rest), and the metadata in the API.
  `test_offline.py` checks each failure, the refused token among them.
  `test_config.py` checks which token the settings keep. `test_images.py` checks that the run lasts
  until its images are there.
- `daemon/tests/test_extension_metadata.py`, with the same fake TMDB: refused fields, the year rule, who
  is asked, an extension that fails, one installed or started again during a search, a locked item, TMDB
  down, no token, then a real extension under
  Deno (`tests/extensions/metadata/`): installed, stopped, started again and removed.

## Known limits

- No retry inside a run beyond one short `429` wait, and no rate limiting beyond calls one after the
  other: the next index run asks what is left.
- shortcut: `none` is not asked again before it expires, 180 days later, even if TMDB adds the title
  meanwhile: a rename to another title, a user correction (#104) or a metadata extension that missed
  titles asks sooner.
- One failure is enough to ask every `none` title again at the next start of an extension, TMDB
  included: the titles it missed are not kept one by one.
- An `age_rating` given by an extension decides what a child profile sees, like the one of TMDB: the
  person who installs an extension with `library.write` trusts it for that.
- shortcut: the pages of a list give the notice of TMDB only, so a poster given by an extension has its
  notice on the detail page but not in the grids nor on Home: these screens show one notice, the first
  they get, and the one of TMDB must never be the one left out. To upgrade: a list of notices in the
  answer, all of them shown.
- The state is in memory: after a restart, a `token_refused`, `unavailable` or `failed` run is `idle`
  again; the lookups it left are asked at the next startup, daily check or index run.
- The daily check only runs while DVL is open (ADR 0007): data of a DVL closed for more than 180 days
  is deleted at its next start, then asked again right away when TMDB answers.
- `episode.age_rating` is not filled: TMDB gives none per episode, so an episode inherits its series.
