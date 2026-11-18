# Daemon (`daemon/`)

## Purpose

The daemon (package `mediad`, proof of concept) is the single authority of the media center
backend, as described in ADR 0002. In its current state it does seven things:

1. connects to a WebDAV share and lists its tree,
2. recognizes movie and episode file names,
3. looks the recognized titles up on TMDB (poster, overview, rating),
4. advertises itself over mDNS as `_mediad._tcp`,
5. relays play commands to the desktop app, which registers as the player on a WebSocket, and
   keeps the last position it reports,
6. authenticates every call with a local token or a device token obtained by pairing (ADR 0004),
7. streams a source file to the player, with `Range` support, so the player never reaches the share.

It is a Python FastAPI application served by uvicorn. Clients reach it over HTTP only.

## Files

| Path (under `daemon/mediad/`) | What it holds |
|---|---|
| `__main__.py` | Entry point (`python -m mediad`): settings, log, app, uvicorn |
| `config.py` | Settings read from the environment ([configuration.md](configuration.md)) |
| `logs.py` | Format and level of the event log ([configuration.md](configuration.md#logging)) |
| `db.py`, `migrations/` | SQLite connection and numbered migrations ([database.md](database.md)) |
| `api/` | HTTP and WebSocket routes (`app.py`), tokens and pairing (`auth.py`), mDNS (`mdns.py`) |
| `library/` | WebDAV client (`webdav.py`), file name recognition (`recognize.py`), TMDB (`tmdb.py`), scan diff (`index.py`, [indexing.md](indexing.md)), catalogue (`catalogue.py`, [catalogue.md](catalogue.md)) |
| `playback/` | Player channel (`player.py`, [player-channel.md](player-channel.md)) |
| `profiles/` | Empty: profiles, resume and parental control (#123, #130, #131) |
| `extensions/` | Empty: extension system (#134, #135, #137) |

`api` is the only package that knows HTTP routes: it uses `library`, `playback`, `config` and `db`,
and none of them imports `api`.

## How it works

- `mediad/api/app.py` holds the HTTP API. A source (a WebDAV URL plus optional credentials) is
  registered in memory, then scanned on demand. Paired devices are kept in the
  [database](database.md) (`MEDIAD_DB`, see [authentication.md](authentication.md)).
- A scan walks the share (`library/webdav.py`, WebDAV `PROPFIND` with depth 1, recursively),
  keeps the video files (`library/recognize.py`, by extension), recognizes each file name, and
  asks TMDB (`library/tmdb.py`) for metadata. TMDB is queried once per distinct
  (kind, title, year) in a scan, not once per file.
- If TMDB fails once during a scan, the scan stops calling it and still returns every file, with
  no metadata.
- At startup, the daemon reads its settings, opens the database and applies the missing migrations,
  then registers the service over mDNS (`api/mdns.py`) and unregisters it at
  shutdown, even when the lifespan ends with an error.
- A failing sub folder on the share does not fail the scan: it is skipped and reported in the
  `errors` list. Only an unreachable or refused root gives an error. The walk stops at 20 folders
  deep (a symlink loop on the share), reported the same way.
- The player channel (`/ws/player`) holds one registered player at a time, in memory. A newer
  registration replaces the previous one; the registration and the last reported position are
  forgotten when the player disconnects. The socket it replaces is closed with code `1000`.
  See [player-channel.md](player-channel.md).
- A media file is streamed through the daemon (`GET /sources/{id}/stream`): it fetches the file from
  the WebDAV source with the source credentials and relays the body chunk by chunk, so the clients
  never hold the share password and nothing is loaded in memory. See [streaming.md](streaming.md).

Recognition rules, in short (`library/recognize.py`, one ordered table `RULES`, one example per rule;
the first rule that answers wins):

1. **SxxEyy marker** (`Show.S01E02.mkv`, also `S01E01E02` and `S01E01-E02-E03` for several episodes).
2. **NxNN marker** (`Show 1x02.mkv`, also `1x01x02`).
3. **Episode word** (`Show - Épisode 1 - Title.mp4`, also `Episode` and `Ep`); the season comes from
   the folder. Outside a season folder, a year after the number makes a movie
   (`Star.Wars.Episode.5.1980.mkv`).
4. **Number in a season folder** (`Show/Season 1/03 - Title.mkv`, also `01-02`, `E05`, `Show.E05`;
   season folders are `Season`, `Saison`, `Staffel`, `Temporada` or `S01`).
5. **Placeholder name** (`test5.mkv`, `VID_20230101_120000.mp4`, `WhatsApp Video 2023-05-06 at
   12.00.00.mp4`): not recognised. A lone year after the word makes a title (`Film.2008.mkv`).
6. **Year**: a 4-digit year (19xx or 20xx) after a separator makes a movie. The last year in the name
   wins (`2012.2009.mkv` is the film `2012` of 2009), a year later than next year is part of the title
   (`Blade Runner 2049.mkv`), and a resolution such as `1920x804` is never a year.
7. **Title only**: the name cleaned of dots, underscores and release tags, if it has a letter.

Release tags: a strong tag (`720p`, `x264`, `WEB-DL`, `1920x1080`...) ends the title; a weak tag
that is also a word (`WEB`, `FRENCH`, `4K`, `PROPER`...) only counts in capitals at the end of the
title, so `Charlotte's Web.mkv` keeps its title. For an episode, the text before the marker is the
series (a year at its end goes to `year`: `Doctor.Who.2005.S01E01`); when it is empty, the nearest folder that is
neither a season folder nor a generic one (`Series`, `Films`...) is used. The text after the marker,
up to the release tags, is the episode title. A leading `[Group]`
tag is dropped. A name that no rule recognises, or an episode with no series name anywhere, comes back
with the kind `unknown`, and the scan does not look it up on TMDB.

## Pages

| Page | What is in it |
|---|---|
| [api.md](api.md) | The routes, who may call them, and the error format |
| [api-client.md](api-client.md) | The generated Dart client (`packages/api_client`) and how to regenerate it |
| [authentication.md](authentication.md) | Local token, device tokens, pairing code, lockout |
| [streaming.md](streaming.md) | `GET /sources/{id}/stream`: Range, validation, limits |
| [player-channel.md](player-channel.md) | `/ws/player` protocol between the daemon, the player and the remotes |
| [data-model.md](data-model.md) | Target database model: entity diagram and field dictionary |
| [catalogue.md](catalogue.md) | What each indexed file is: movie, series, season, episode, files to review |
| [database.md](database.md) | SQLite file, connection settings, migrations and how to add one |
| [configuration.md](configuration.md) | Environment variables and the event log |
| [run-and-test.md](run-and-test.md) | Commands to run, test, package and containerize the daemon |
| [known-limits.md](known-limits.md) | Shortcuts and what is not verified |
