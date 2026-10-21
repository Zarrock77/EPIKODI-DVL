# Daemon (`daemon/`)

## Purpose

The daemon (package `mediad`, proof of concept) is the single authority of the media center
backend, as described in ADR 0002. In its current state it does five things:

1. connects to a WebDAV share and lists its tree,
2. recognizes movie and episode file names,
3. looks the recognized titles up on TMDB (poster, overview, rating),
4. advertises itself over mDNS as `_epikodi._tcp`,
5. relays play commands to the desktop app, which registers as the player on a WebSocket, and
   keeps the last position it reports.

It is a Python FastAPI application served by uvicorn. Clients reach it over HTTP only.

## How it works

- `mediad/app.py` holds the HTTP API. A source (a WebDAV URL plus optional credentials) is
  registered in memory, then scanned on demand.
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
  forgotten when the player disconnects. See "Player channel" below.

Recognition rules, in short:

- An episode is recognized from an `SxxEyy` or `NxNN` marker; the text before it is the title.
- A movie is recognized from a 4-digit year (19xx or 20xx) after a separator. The title is greedy,
  so the last year in the name wins (a year that is part of the title is kept in the title).
- A year is never taken from a resolution such as `1920x804`: a year followed by a digit or by
  `x` and a digit is ignored.
- Without a year, the whole stem (cleaned of dots and underscores) is the title.

## Public entry points

HTTP routes (also described by the generated OpenAPI schema, served at `/docs` and `/openapi.json`):

| Method | Path | Purpose |
|---|---|---|
| GET | `/health` | Liveness check, returns `{"status": "ok"}`. Open, no authentication. |
| POST | `/sources` | Register a source. Body: `url`, optional `username` and `password`. Answers `201` with `id` and `url`. |
| GET | `/sources` | List the registered sources (`id`, `url`). Never returns the password. |
| POST | `/sources/{source_id}/scan` | Walk the source and return its video files. |
| POST | `/player/play` | Forward a play command to the registered player. Body: `url`, `title`. Answers `200` with `{"status": "sent"}`. |
| GET | `/player` | `{"connected": bool, "state": ...}`: whether a player is registered, and its last report (`null` before the first one). |
| WebSocket | `/ws/player` | Where the desktop app registers as the player. Protocol below. |

Scan response: `source`, `items` (each with `path` relative to the share root, `size`, `kind`,
`title`, `year`, `season`, `episode` and `metadata`, which is `null` when no match or no TMDB
answer), `errors` (skipped folders), `tmdb` (`ok`, `no_token`, or `unavailable`) and `attribution`
(the TMDB notice the UI must display).

Errors: `409` when `POST /player/play` finds no registered player (or one that just left), `404` for an unknown source, `502` when the share cannot be reached or answers something
other than a WebDAV listing, `422` for an invalid body (a URL that is not plain `http(s)`, or a login
written inside the URL, or a play body with an empty `url` or no `title`).

### Player channel

All messages are JSON text frames with a `type` field. The connection itself is the registration:
there is no hello message and no authentication yet.

| Direction | Message | Meaning |
|---|---|---|
| daemon to player | `{"type": "play", "url": "...", "title": "..."}` | Open this media full screen. `url` is an http URL or a file path the player can open; a new `play` replaces the video that is playing. |
| player to daemon | `{"type": "position", "position_ms": 12000, "duration_ms": 90000, "playing": true}` | Where the player is. Sent when the second or the `playing` flag changes (about once per second), and again after a reconnection. `duration_ms` is `0` until known. |

The daemon ignores a message that is not JSON or does not match this shape (wrong `type`, negative
value) and keeps the connection. The desktop app does the same with commands it does not know.
The `position` report of a player that was replaced by a newer one is ignored. Later commands from
the ADR (`pause`, `seek`, `volume`, tracks) are not defined yet.

Python entry points:

- `mediad.app.create_app(...)`: builds the application. Parameters let tests inject a TMDB token,
  HTTP transports for WebDAV and TMDB, and a registrar.
- `mediad.app.create_app_from_env()`: factory used in production, reads the environment.
- `mediad.app.listen_address()`: host and port the server binds to.
- `mediad.webdav.list_dir()` and `mediad.webdav.walk()`: WebDAV listing and recursive walk.
- `mediad.recognize.recognize()`, `is_video()`: file name recognition.
- `mediad.tmdb.lookup()`: TMDB search; raises `TmdbUnavailable` on failure.
- `mediad.app.PlayRequest` and `PositionReport`: the two message models of the player channel.
- `mediad.mdns.ZeroconfRegistrar`: mDNS registration; `Registrar` is the protocol it implements.
- `mediad/__main__.py`: runs uvicorn with the factory (`python -m mediad`).

## Configuration

Read from the environment (the daemon does not load `.env` itself; the command line does it, see
below). All variables are optional.

| Variable | Default | Meaning |
|---|---|---|
| `TMDB_READ_TOKEN` | unset | TMDB "API Read Access Token" (v4). Without it, scans return items with no metadata and `tmdb: "no_token"`. |
| `MEDIAD_HOST` | `127.0.0.1` | Address to bind, and address advertised over mDNS. |
| `MEDIAD_PORT` | `8000` | Port to bind, and port advertised over mDNS. |
| `MEDIAD_MDNS_NAME` | `EpiKodi daemon` | Instance name of the mDNS service. |
| `MEDIAD_MDNS` | `on` | `off` turns the mDNS advertisement off. Set to `off` in the Docker image. |

`daemon/.env.example` lists these variables. The real `.env` is git-ignored at the repository level.

Other values are fixed in the code: the HTTP timeout to WebDAV and TMDB is 10 seconds, and the TMDB
poster size is `w342`.

## How to run and test

Requirements: `uv`. The WebSocket route needs the `websockets` package (a dependency of the project, also bundled in the executable). Run every command from the `daemon/` folder.

- Install the dependencies: `uv sync`.
- Run the tests: `uv run pytest`. The suite has 46 tests. It needs no internet and no TMDB token:
  WebDAV is tested against a real local WebDAV server, and TMDB and the failure cases use mocked
  HTTP transports. The only network used is the loopback interface.
- Start with a demo library: `uv run python scripts/demo_webdav.py` serves empty files with
  realistic names over WebDAV on `http://127.0.0.1:8080/media`. The files are created in
  `daemon/media-demo/`, which is git-ignored.
- Start the daemon: `uv run python -m mediad`, listening on `http://127.0.0.1:8000`. To load a TMDB
  token from a `.env` file: `uv run --env-file .env python -m mediad`.
- Run in a container: `docker build -t epikodi-mediad daemon`, then
  `docker run -d -p 127.0.0.1:8000:8000 epikodi-mediad` (details in `daemon/README.md`). The image
  (`daemon/Dockerfile`) installs from `uv.lock`, runs as a non-root user and has a health check.
  mDNS is off inside it, and the port must stay published on the loopback until authentication exists.
- Build a single executable: `uv run python scripts/build_exe.py`. The result is `daemon/dist/mediad`
  (`mediad.exe` on Windows). PyInstaller does not cross-compile: build on each target OS.

Tests live in `daemon/tests/`: `test_recognize.py` (name recognition, including the hard cases),
`test_webdav.py` (listing and walking), `test_tmdb.py` (lookup and failure), `test_api.py` (HTTP
routes, scan behaviour, error cases), `test_mdns.py` (lifespan, environment, service type), `test_player.py` (player channel: forwarding, 409, position reports, ignored garbage, disconnection, replacement).
The shared fixtures are in `conftest.py` and `dav_mock.py`.

## Known limits

Each limit below is either a `shortcut:` note in the code or stated in `daemon/README.md`.

- **No authentication.** Anyone who can reach the port can register sources and scan them. The server
  only binds to `127.0.0.1` for that reason. The pairing design (the code cites an ADR 0004 that is
  not in `docs/adr/` yet) will replace it.
- **Credentials are kept in memory, in clear text.** Sources, passwords included, are lost on restart.
  Encrypted storage is needed before any persistence.
- **File name recognition is regex-based.** It covers the common patterns only. It will be replaced
  by a dedicated parser (`guessit` or a rule table) with a hard-case test set (issue S1-02).
- **Episodes resolve to their series only.** The TMDB lookup does not fetch the episode itself
  (season and episode endpoint), see issue S2-01.
- **mDNS advertises the bind address as is.** With the default `127.0.0.1`, other devices discover the
  daemon but cannot reach it. `0.0.0.0` is not advertisable either. Only IPv4 addresses are advertised.
  The address is resolved when the app is created.
- **No incremental scan.** Every scan walks the whole share and calls TMDB for every distinct title.
  Nothing is cached between scans.
- **The player channel is open and minimal.** Same exposure as the rest of the API (loopback only, no
  authentication), one player at a time, no ping: a player that vanishes without closing is only
  noticed when the next send fails (`409`). The replaced player's socket is not closed by the
  daemon. Only `play` goes down and only `position` goes up. The reported state is not exposed
  to the mobile app beyond `GET /player`.
- **No database, no SMB.** Only WebDAV is implemented.
- **Demo library is empty files.** They can be listed and recognized, not played. The real demo
  library with licensed media is issue S1-13.
- **Platforms.** The executable build, with the WebSocket route, is checked on Windows 11 only. Linux and macOS
  are not checked yet.
