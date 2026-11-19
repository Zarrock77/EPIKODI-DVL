# Desktop app: talking to the daemon

Part of the [desktop app documentation](README.md).

## Daemon client (`lib/daemon_client.dart`)

Public entry points:

- `abstract class DaemonClient` with `sources()`, `addSource(url, {username, password})`,
  `scan(sourceId)`, `createPairingCode()`, `devices()`, `revokeDevice(id)`, plus `baseUrl`,
  `authHeaders` and `streamUrl(sourceId, path)`. Tests replace it with a fake.
- `class HttpDaemonClient(baseUrl, {token, adapter})`: the implementation, built on the client
  generated from the OpenAPI schema ([`packages/api_client`](../daemon/api-client.md)) over a Dio
  that carries `Authorization: Bearer <token>` when `token` is not null and a 2-minute timeout.
  `adapter` replaces Dio's HTTP adapter in tests. A non-2xx answer (`DioException` with a response)
  becomes the daemon's `detail` (or a generic message, or the token hint on 401); no response means
  "Cannot reach the daemon". `GET /sources/{id}/stream` is generated as `Future<void>`, so the
  player keeps using `streamUrl` and `authHeaders`.
- `class DaemonException`: the only error the screens handle. Its `message` is meant for the user.
- Models (app-level, built from the generated ones with `from`): `Source`, `ScanResult`, `MediaItem` (with `label` and `isEpisode`), `Metadata`,
  `PairingCode` (`code`, `expiresIn`), `PairedDevice` (`id`, `name`).

Routes used (all served by the daemon, see `daemon/mediad/api/app.py`):

| Method and path | Used by | Notes |
|---|---|---|
| `GET /sources` | `sources()` | Returns `id` and `url` of each source (the daemon also sends `kind`, `name`, `content`, `last_scan_at`) |
| `POST /sources` | `addSource()` | Body: `kind` (default `webdav`), `url`, `name`, `content` (default `mixed`), and `username` / `password` only when not empty. Answers 201. The WebDAV form sends the host of the URL as the name |
| `POST /sources/{id}/scan` | `scan()` | Returns `items`, `errors`, `tmdb` (`ok`, `no_token`, `unavailable`) and `attribution` |
| `POST /pairing` | `createPairingCode()` | Local token only. Returns `code` (6 digits) and `expires_in` (seconds) |
| `GET /devices` | `devices()` | Local token only. Returns `id` and `name` of each paired phone |
| `DELETE /devices/{id}` | `revokeDevice()` | Local token only. Answers 204; 404 for an unknown id |
| `GET /sources/{id}/stream?path=...` | `streamUrl()` + `authHeaders` | Fetched by libmpv, not by the client. `path` is the scan path (starts with `/`), sent as an encoded query parameter. The daemon forwards `Range`, answers 200 or 206, 404 for an unknown source, 400 for an unclean path, 502 when the share fails |

Error handling: a status 401 (missing or wrong token) becomes a message that says to let the app
start the daemon, or to set `MEDIAD_LOCAL_TOKEN` to the token of the daemon that runs. A network failure becomes `Cannot reach the daemon at <base URL>.`. A status 400 or
more returns the `detail` of the response when it is a string, otherwise a generic message with the
status code. Response bodies are decoded as UTF-8 by the client itself, because the daemon sends no
charset.

## Starting the daemon (`lib/daemon_launcher.dart`)

`DaemonLauncher(baseUrl, {command})` (and, for tests, `environment`):

1. `ensureRunning()` first reads `MEDIAD_LOCAL_TOKEN` from the app environment, then calls
   `GET /health` (1 s timeout). If it answers, the daemon is reused and will never be stopped by this
   app; the token to use is the one from the environment (null if unset: the daemon will answer 401).
2. Otherwise, if the URL host is `127.0.0.1`, `localhost` or `::1`, it starts the daemon with
   `MEDIAD_PORT` set to the port of the URL and `MEDIAD_LOCAL_TOKEN` set to a new token
   (`DaemonLauncher.generateToken()`: 32 bytes from `Random.secure`, hex, kept in memory and never
   written to disk), then polls `/health` every 200 ms for up to 30 s. A daemon
   on another machine is never started.
3. It throws `DaemonException` if the executable cannot be run, if the process exits before
   answering, or if it does not answer in time (the process is then killed).
4. `token` is the token to send, valid once `ensureRunning()` returned; `main()` gives it to
   `HttpDaemonClient` and `PlayerLink`.
5. `stop()` kills the process tree if this launcher started it. On Windows it uses
   `taskkill /T /F`, because the daemon is a tree (`uv` or the PyInstaller bootloader spawn the real
   Python process) and killing the root alone leaves the daemon running; elsewhere `kill()`.

The command to run, in order (`DaemonLauncher.resolveCommand`):

1. `MEDIAD_COMMAND`, as a whole command line (`--dart-define=MEDIAD_COMMAND=...` first, then the
   environment variable of the same name).
2. The `mediad` executable (`mediad.exe` on Windows) in the same folder as the app executable.
3. `uv run --directory ../../daemon python -m mediad`, relative to the working directory, which is
   right for `flutter run` from `apps/desktop`.

The daemon inherits the environment of the app (so `TMDB_READ_TOKEN` must be set there; the `.env`
file of the daemon is not loaded by this default command) and its output is forwarded to the console
of the app, if any.

Its standard input is a pipe that the app keeps open and never writes to, and `MEDIAD_EXIT_WITH_PARENT=1`
is set. When the app process ends in any way (crash, kill, `flutter run` stopped) the OS closes the
pipe and the daemon shuts down by itself, so no orphan daemon keeps a token that the next launch does
not know (which would answer 401 forever). See [the daemon configuration](../daemon/configuration.md).

shortcut: a hot restart keeps the same process, so the pipe stays open and the restarted app finds a
daemon whose token it lost (401). Stop the app instead of hot-restarting when the daemon matters; not
checked yet with the PyInstaller executable.
