# Daemon: playback progress and resume

Part of the [daemon documentation](README.md). User story #123, task #296.

The daemon remembers, for each profile, where it stopped in each media and whether it watched it
to the end. A client reads it from the catalogue and offers « Resume » or « Start over » (#297); the
home screen lists what can be continued (#114). The table is `progress`
([data-model.md](data-model.md)).

## When the position is saved

The daemon saves it from the reports of the player on `/ws/player`
([player-channel.md](player-channel.md)). It listens to the same playback events as the clients of
`/ws/events` ([events.md](events.md)), and saves before the event goes out, so a client that reads
the progress when it hears `playback.stopped` finds it.

| Event | Saved |
|---|---|
| `playback.started` | Nothing yet: the profile and the media are chosen (below) |
| `playback.position` | When 10 seconds or more have passed since the last save (or since the start) |
| `playback.paused` | At once |
| `playback.stopped` | At once, whatever the reason: stopped by the user, the end of the media, an error, another media started, or the player that disconnected or was replaced |

At most the last 10 seconds are lost if the daemon itself stops abruptly.

Nothing is saved for a media outside the library (a cast, `media_id` `null`), for a `media_id` that
is not a file of the library, or before the TV chose a profile (no active profile). A player that
only sends positions, without `started`, saves nothing either.

## Which profile

The profile that is active when the media starts (`playback.started`). Every save of that playback
goes to it, even if the TV switches profile in the middle: the position belongs to who started
watching. The next media started goes to the profile active then. Two profiles keep two positions
for the same media.

If the profile, or the file (its source removed), is deleted during the playback, the next save
finds nothing to attach to and the playback is no longer followed.

## Rules

| Rule | Value | Effect |
|---|---|---|
| Watched | position at 90 % of the duration or more, or the player reports the reason `ended` | `watched` becomes `1` and the resume point is cleared, so the next start begins at 0 |
| First seconds | position under 30 seconds | No resume point: the position is saved as 0. Only the viewer stopping early (the reason `stopped`, or another media started) clears an older resume point; a pause, a regular save or an error (a source that is down, a file that does not open, a player that crashed or left) keeps it, so a failure never loses the place |
| Duration | as the player reports it | An unknown duration (0) keeps the last known one; the 90 % rule waits for a known duration |
| Watched stays | once watched | Watching it again does not clear `watched`; stopping in the middle gives it a resume point again, so it is offered as « Resume » |

The values are constants at the top of `mediad/profiles/progress.py` (`SAVE_EVERY`,
`NO_RESUME_BEFORE_MS`, `WATCHED_PERCENT`). A file renamed and found again by its fingerprint keeps
its progress, since its `media` row and id stay ([indexing.md](indexing.md)); so does a `missing`
file, until its source is removed.

## What the API shows

Every movie (`GET /movies`, `GET /movies/{id}`) and every episode (`GET /seasons/{id}/episodes`)
carries the `progress` of the active profile in its file:

```json
"progress": {"resume_position_ms": 754000, "duration_ms": 5400000, "watched": false}
```

- `resume_position_ms` is `null` when there is no resume point: start from the beginning.
- `duration_ms` is `null` until the player measured it.
- A media the profile never played, or any media before the TV chose a profile, answers
  `{"resume_position_ms": null, "duration_ms": null, "watched": false}`.

`GET /continue-watching` lists what the active profile stopped in the middle of, last saved first,
paginated like the other lists (`limit`, `offset`; ADR 0003, section 4). It holds the present movies
and episodes with a resume point; a watched media without one, a missing file and a file to review
are left out. Each item:

| Field | Meaning |
|---|---|
| `kind` | `movie` or `episode` |
| `id` | The movie id (`GET /movies/{id}`) or the episode id |
| `title`, `year` | Of the movie, or of the series of the episode |
| `series_id`, `season_number`, `episode_number`, `episode_title` | For an episode; `null` for a movie |
| `media_id`, `stream_url` | The file, and the route that streams it |
| `progress` | As above; `resume_position_ms` is never `null` here |
| `updated_at` | Last save, ISO 8601 UTC |
| `poster` | The thumbnail of the movie, or of the series of the episode ([image-cache.md](image-cache.md)); `null` without one |

The page also has `attribution`, the TMDB notice to show with its data, or `null`
([enrichment.md](enrichment.md#attribution)).

Before the TV chose a profile, it answers `409` `no_active_profile`, like every per-profile route
([profiles.md](profiles.md#active-profile)). Any token may read it.

## Code and tests

- Table: `mediad/migrations/0008_progress.sql`, deleted with its profile or its file
  (`ON DELETE CASCADE`).
- Rules and saving: `mediad/profiles/progress.py`: `save_progress` applies the rules,
  `ProgressRecorder` follows the playback and decides when to save, `progress_of` reads the
  progress of the active profile for a page of the catalogue. `create_app` passes every event of the
  player channel to the recorder, with the injected `clock` (`mediad/api/app.py`).
- Routes: the `progress` field and `GET /continue-watching` in `mediad/api/catalogue.py`.
- Tests: `uv run pytest tests/test_progress.py` (#298), offline. A fake player on `/ws/player`
  drives the daemon with the injected clock, over a local folder holding a movie, an episode and a
  file to review; each report returns once its event is read on `/ws/events`, so the save is done.
  They cover every rule of this page: the saves every 10 seconds, on pause and on each kind of stop,
  and across a restart; nothing saved outside the library, for a player that never sends `started`,
  or before a profile is chosen; two profiles, a profile switch during a playback, and a profile or
  a file deleted during one; two profiles that do not see each other's progress, through the TV and
  a phone, and a deletion that keeps the other's; the 90 % mark, `ended`, the first 30 seconds (an older resume point
  cleared by a stop, kept by an error, a pause or a regular save), an unknown duration, a media
  watched again; a renamed, missing then found again file; a failed save; a time too large to store;
  and the `progress` field and `GET /continue-watching`.
- The test client is entered (`with`), so the player and `/ws/events` share one event loop as under
  uvicorn: with a loop per WebSocket, an event can stay unread and the test hangs.

## Known limits

- **No event when a progress changes.** A client reads the catalogue or `GET /continue-watching`
  again after `playback.stopped` (`shortcut:` in `mediad/profiles/progress.py`).
- **No route to mark a media watched or not watched by hand** yet.
