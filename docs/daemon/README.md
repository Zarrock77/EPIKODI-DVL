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

## How it works

- `mediad/app.py` holds the HTTP API. A source (a WebDAV URL plus optional credentials) is
  registered in memory, then scanned on demand. Paired devices are kept in a SQLite file
  (`MEDIAD_DB`, see [authentication.md](authentication.md)).
- A scan walks the share (`mediad/webdav.py`, WebDAV `PROPFIND` with depth 1, recursively),
  keeps the video files (`mediad/recognize.py`, by extension), recognizes each file name, and
  asks TMDB (`mediad/tmdb.py`) for metadata. TMDB is queried once per distinct
  (kind, title, year) in a scan, not once per file.
- If TMDB fails once during a scan, the scan stops calling it and still returns every file, with
  no metadata.
- At startup, the app registers the service over mDNS (`mediad/mdns.py`) and unregisters it at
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

Recognition rules, in short:

- An episode is recognized from an `SxxEyy` or `NxNN` marker; the text before it is the title.
- A movie is recognized from a 4-digit year (19xx or 20xx) after a separator. The title is greedy,
  so the last year in the name wins (a year that is part of the title is kept in the title).
  A year later than next year is not a year: `Blade Runner 2049.mkv` is the title
  `Blade Runner 2049` with no year.
- A year is never taken from a resolution such as `1920x804`: a year followed by a digit or by
  `x` and a digit is ignored.
- Without a year, the whole stem (cleaned of dots and underscores) is the title.

## Pages

| Page | What is in it |
|---|---|
| [api.md](api.md) | The routes, who may call them, and the error format |
| [api-client.md](api-client.md) | The generated Dart client (`packages/api_client`) and how to regenerate it |
| [authentication.md](authentication.md) | Local token, device tokens, pairing code, lockout |
| [streaming.md](streaming.md) | `GET /sources/{id}/stream`: Range, validation, limits |
| [player-channel.md](player-channel.md) | `/ws/player` protocol between the daemon, the player and the remotes |
| [data-model.md](data-model.md) | Target database model: entity diagram and field dictionary |
| [configuration.md](configuration.md) | Environment variables and the event log |
| [run-and-test.md](run-and-test.md) | Commands to run, test, package and containerize the daemon |
| [known-limits.md](known-limits.md) | Shortcuts and what is not verified |
