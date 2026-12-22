# ADR 0011: Keeping TMDB data 6 months at most

- **Status**: proposed, to be reviewed by the group
- **Date**: 2026-12-22
- **Decision makers**: the group: Jean-Jacques Delegue (`Zarrock77`), Stanislas (`stanislas-vaudois`),
  Côme le Masne de Chermont (`comelemasnedechermont`)
- **Depends on**: ADR 0005 (data storage and image cache), ADR 0007 (the daemon runs while DVL is open),
  ADR 0010 (the token shipped with DVL: its terms are followed)
- **For**: #514, part of user story #513

## Context

The TMDB API terms (version of 2023-10-20, section 1.C) forbid to "Cache, for longer than 6 months,
any information obtained through or from TMDB or the TMDB APIs". `CLAUDE.md` makes following the terms
of an external API a non-negotiable rule, and asks that DVL stays usable without internet.

Until now DVL kept TMDB data for good: a found film was never asked again
([enrichment](../daemon/enrichment.md)), and an image only left the cache when it was full
([image cache](../daemon/image-cache.md)).

What is TMDB data in DVL: the details of films and series (synopsis, runtime, age rating, rating,
genres, cast, TMDB id), the title, synopsis and poster of seasons, the title, synopsis, air date and id
of episodes, and the poster and backdrop files. What is not: the titles and years read from the file
names, the playback progress, the profiles, the covers read from audio files, and what a user corrects.

The daemon only runs while DVL is open (ADR 0007): nothing can refresh the data while it is closed.

## Options compared

All options refresh the data before it is 6 months old. They differ on data that TMDB could not
refresh in time: a computer offline for months, or a blocked token nobody replaced (ADR 0010).

| | 1. Delete it at 6 months | 2. Keep it while TMDB cannot be reached |
|---|---|---|
| TMDB terms | Followed in every case | Broken in that case: an exception to argue at the defence |
| Without internet for months | The library works with the names of the files: playback, progress and profiles stay; posters and synopses come back when TMDB answers | Everything stays |
| Child profiles | The age ratings go, so the films without one are hidden from them, as any film without a rating | Unchanged |
| Code | A deletion step, and the episode titles read again from the file names | Nothing more than the refresh |

## Decision

**Option 1: TMDB data is refreshed after 150 days, and deleted after 180 days when it could not be.**

1. **Dates**: each film, series and season row stores when TMDB was asked for it (`fetched_at`), and
   each image when its files were downloaded (migration `0014_tmdb_fetched_at.sql`). The episodes
   follow their season. Data fetched before the migration gets the start of the project
   (2026-10-19): no DVL database holds older TMDB data, so its 6 months never end later than they
   should.
2. **Refresh after 150 days** (about 5 months), without a scan: at startup and then every day while it
   runs, the daemon starts an enrichment for each source that holds data older than that, items it
   still has to ask, or images of its films, series and seasons that are older than that or were
   deleted. A found film or series is asked by its TMDB id (one call, no search, so a refresh never
   changes what was matched), each season in one call, and both sizes of each image are downloaded
   again. That leaves a month of daily tries before the limit, for the images too.
3. **Deletion after 180 days**, shorter than any 6 months, at the same check, also without a token or
   without internet: the TMDB details go, with the genres and cast, the genre names nothing uses any
   more, and the image files (their rows stay, like evicted images). Episodes take back the title of
   their file name. A film or series goes back to "not asked", so it is searched again when TMDB
   answers; a title TMDB did not know is asked again then too.
4. **Corrections** (`locked`, #104): a refresh or a deletion never changes their title, year, TMDB id
   or `match`. Their TMDB details are refreshed by that id, and deleted like the others.
5. **What is not TMDB's is never deleted**: names read from the files, progress, profiles, sources,
   covers of audio files.
6. **Gone from TMDB**: a film or series whose id TMDB no longer has keeps its data until it expires. A
   season TMDB no longer has loses its data at once, and so does an episode TMDB no longer lists.

## Alternatives considered

| Option | Why not |
|---|---|
| Keep the data while TMDB cannot be reached (option 2) | Breaks the TMDB terms, a non-negotiable rule of `CLAUDE.md` |
| Refresh only when a source is scanned | A source nobody scans for 6 months would lose its data |
| Delete without refreshing | The library would lose its posters every 6 months |
| Refresh by searching the title again | Two calls instead of one, and a search can match another film than the one found before |
| Ask the image host whether a file changed (`If-Modified-Since`, `304`) | Less traffic, but the terms do not say whether a `304` starts the 6 months again, and each file would need its date or tag stored: a later optimisation |

## Consequences

Positive:

- No TMDB data or image stays more than 180 days, without an exception to defend.
- The lookups an interrupted run left are asked at the next startup or daily check, not only at the
  next scan.
- A title TMDB adds later is found within 6 months, without a rename.

Negative:

- After 6 months without TMDB (offline, or a blocked token), the posters, synopses and ratings go: the
  library shows the names of the files, and child profiles stop seeing the films that lost their age
  rating.
- Every 5 months or so, each film and series costs one call again, each season one, and each image
  its two sizes again (a few hundred kilobytes per film).
- The check only runs while DVL is open. Data of a DVL left closed for more than 6 months is deleted
  at its next start, then asked again at once when TMDB answers.
- The data fetched before migration `0014` is all refreshed around 2027-03-18 (150 days after
  2026-10-19), in one go per source.

## To validate

- Reviewed by another member.
- The tests of `daemon/tests/test_freshness.py` (a fake clock): data that is recent, getting old and
  expired, TMDB or its image host unreachable, a correction refreshed and deleted, the progress kept,
  the migration.

## Related decisions

- ADR 0005: data storage and image cache (section 4: the cache this ADR dates).
- ADR 0007: packaging and daemon lifecycle (the daemon runs while DVL is open).
- ADR 0010: shipping a TMDB token with DVL (the terms followed on the cache).
