# Desktop app: talking to the daemon

Part of the [desktop app documentation](README.md).

## Daemon client (`lib/daemon_client.dart`)

Public entry points:

- `abstract class DaemonClient` with `movies(offset, limit)`, `series(offset, limit)`, `sources()`,
  `addSource(url, {username, password})`, `createPairingCode()`, `devices()`, `revokeDevice(id)`,
  `subtitles(mediaId)`, plus `baseUrl` and `authHeaders`. Tests replace it with a fake (`test/fake_client.dart`).
  `HttpDaemonClient` also has `streamUrl(sourceId, path)`, for the measuring tools of `tool/` that
  play one file by its path.
- `class HttpDaemonClient(baseUrl, {token, adapter})`: the implementation, built on the client
  generated from the OpenAPI schema ([`packages/api_client`](../daemon/api-client.md)) over a Dio
  that carries `Authorization: Bearer <token>` when `token` is not null and a 2-minute timeout.
  `token` can be set again: it is read on every call (`main()` sets it once the daemon answers).
  `adapter` replaces Dio's HTTP adapter in tests. A non-2xx answer (`DioException` with a response)
  becomes the daemon's `detail` (or a generic message, or the token hint on 401); no response means
  "Cannot reach the daemon". `GET /sources/{id}/stream` is generated as `Future<void>`, so the
  player keeps using `streamUrl` and `authHeaders`.
- `class DaemonException`: the only error the screens handle. Its `message` is meant for the user.
- Models (app-level, built from the generated ones): `Source`, `CatalogueItem` (`id`, `title`,
  `year`, and for a movie `mediaId` and `streamUrl`), `CataloguePage` (`items`, `total`),
  `PairingCode` (`code`, `expiresIn`), `PairedDevice` (`id`, `name`), `SubtitleFile` (`id`,
  `fileName`, `url`, `language`, `forced`, `hearingImpaired`).

Routes used (all served by the daemon, see `daemon/mediad/api/app.py`):

| Method and path | Used by | Notes |
|---|---|---|
| `GET /sources` | `sources()` | Returns `id` and `url` of each source (the daemon also sends `kind`, `name`, `content`, `last_scan_at`) |
| `POST /sources` | `addSource()` | Body: `kind` (default `webdav`), `url`, `name`, `content` (default `mixed`), and `username` / `password` only when not empty. Answers 201, or 502 with `share_login_refused`, `source_unreachable` or `not_a_share` when the share fails its check |
| `POST /sources/check` | `checkSource()` | Same body as `addSource()`. Answers 204, or the error `POST /sources` would answer: the « Test the connection » button of the share form |
| `GET /movies`, `GET /series` | `movies()`, `series()` | `limit` and `offset`, sorted by title. The `stream_url` of a movie, a route of the daemon, is made absolute against `baseUrl` |
| `POST /pairing` | `createPairingCode()` | Local token only. Returns `code` (6 digits) and `expires_in` (seconds) |
| `GET /devices` | `devices()` | Local token only. Returns `id` and `name` of each paired phone |
| `DELETE /devices/{id}` | `revokeDevice()` | Local token only. Answers 204; 404 for an unknown id |
| `GET /media/{id}/subtitles` | `subtitles()` | The subtitle files next to a video ([daemon subtitles](../daemon/subtitles.md)); each `url`, a route of the daemon, is made absolute against `baseUrl` |
| `GET /sources/{id}/stream?path=...` | the `streamUrl` of a `CatalogueItem` + `authHeaders` | Fetched by libmpv, not by the client. `path` is the path in the source (starts with `/`), sent as an encoded query parameter. The daemon forwards `Range`, answers 200 or 206, 404 for an unknown source, 400 for an unclean path, 502 when the share fails |

Error handling: a status 401 (missing or wrong token) becomes a message that says to let the app
start the daemon, or to set `MEDIAD_LOCAL_TOKEN` to the token of the daemon that runs. A network failure becomes `Cannot reach the daemon at <base URL>.`. A status 400 or
more returns the `detail` of the response when it is a string, otherwise a generic message with the
status code. Response bodies are decoded as UTF-8 by the client itself, because the daemon sends no
charset.

## Starting the daemon (`lib/daemon_launcher.dart`)

`DaemonLauncher(baseUrl, {command})` (and, for tests, `environment`):

1. `ensureRunning()` first reads `MEDIAD_LOCAL_TOKEN` from the app environment, then calls
   `GET /health` (1 s timeout). If it answers, the daemon is reused and will never be stopped by this
   app; the token to use is the one from the environment (null if unset). It then calls `GET /sources`
   with that token: a 401 is an error (the daemon refuses our token), any other answer is accepted.
2. Otherwise, if the URL host is `127.0.0.1`, `localhost` or `::1`, it starts the daemon with
   `MEDIAD_PORT` set to the port of the URL, `MEDIAD_HOST=0.0.0.0` when it is the bundled `mediad`
   (see [the daemon command](#the-daemon-command)) and `MEDIAD_LOCAL_TOKEN` set to a new token
   (`DaemonLauncher.generateToken()`: 32 bytes from `Random.secure`, hex, kept in memory and never
   written to disk), then polls `/health` every 200 ms for up to 30 s. A daemon
   on another machine is never started.
3. It throws `DaemonException`, with a message for the user, in four cases told apart:
   - the executable cannot be found or run (`ProcessException`);
   - the process exits before answering. The exit code of `daemon/mediad/__main__.py` picks the
     message: `2` a wrong setting, `1` most often a database it cannot open, any other code is
     given as is. The last non-empty line the daemon wrote on its error output is quoted, with our
     token replaced by `<token>`;
   - it does not answer in time (the process is then killed);
   - a daemon already running refuses our token (step 1).
   No message contains a token. The daemon's output and error output are still forwarded to our
   console, line by line, with our token replaced by `<token>`.
4. `token` is the token to send, valid once `ensureRunning()` returned; `main()` sets it on
   `HttpDaemonClient`, `PlayerLink` and `EventLink`.
5. `stop()` stops the daemon if this launcher started it (`stopProcess`). It first closes the
   daemon's standard input: with `MEDIAD_EXIT_WITH_PARENT=1` the daemon then shuts down cleanly and
   sends its mDNS goodbye, so the phones drop it at once ([discovery.md](../daemon/discovery.md#stop-and-goodbye)).
   A daemon still running 3 s later is killed with its whole tree. On Windows that uses
   `taskkill /T /F`, because the daemon is a tree (`uv` or the PyInstaller bootloader spawn the real
   Python process) and killing the root alone leaves the daemon running; elsewhere `kill()`.

## After a crash

Once `ensureRunning()` returned, `DaemonLauncher.events` (a broadcast stream) says what happens to
the daemon:

- **A daemon this launcher started** is watched through its `exitCode`. `stop()` forgets the process
  before killing it, so only an exit we did not ask for counts as a crash. The launcher then waits
  `restartDelay` (1 s) and starts it again with a **new token**, at most `maxRestarts` (3) times in
  a row; a daemon that ran for more than `stableAfter` (1 min, measured with a `Stopwatch`, so a
  change of the system clock does not count) before it crashed starts a new series. A successful
  restart sends `null`. When the restarts fail (each attempt is the same start as above, with the
  same error messages) or the daemon keeps crashing, it gives up and sends a `DaemonException`.
- A restart is accepted only if the new token works: `/health` is open, so an older daemon that
  still holds the port (a child left behind by `uv` or the PyInstaller bootloader) would answer it.
  After `/health`, `GET /sources` is called with the new token; a 401 kills the new process and the
  attempt fails with « Another daemon holds port … ».
- `stop()` bumps a generation counter. A restart waiting for its delay, or a start still waiting
  for `Process.start` or for `/health`, sees the change and gives up without sending anything; a
  process started meanwhile is killed. `ensureRunning()` starts with `stop()`, so a daemon of ours,
  or a restart under way, never stays running untracked next to the new start.
- **A reused daemon** (not started by us, or on another machine) is not restarted: `GET /health`
  is checked every `watchInterval` (2 s), and `missedChecks` (3) failures in a row send a
  `DaemonException` that says it stopped and that this app does not restart it, about 6 s after the
  stop. Retry then starts our own daemon when the URL is on this machine. A single failure is not a
  stop: one slow answer, or a kept-alive connection the daemon closes just as a check reuses it, must
  not bring up the error screen while the daemon runs. The interval stays under uvicorn's keep-alive
  timeout (5 s) for the same reason: at 5 s, the two met and a running daemon was reported stopped.

`main()` sets `launcher.token` on `HttpDaemonClient` (read on every call), `PlayerLink` and `EventLink`
(read at each connection) on every event, before `DaemonGate` sees it. Both channels lose their socket
when the daemon dies and reconnect by themselves, with the new token, within `retryDelay` (2 s).

`DaemonGate` (below) reacts to the events:

- `null`: it goes back to the first route (a player or a dialog on top used the old daemon), builds
  the library again (it reloads its sources and scans), and shows a notice: an icon (`restart_alt`)
  and the sentence « The daemon stopped and was started again. The screen was reloaded. » in a
  `SnackBar` (10 s, the SnackBar theme: `surface2`, the icon in `text`), also announced with
  `announce` (`lib/speech.dart`);
- an error: back to the first route too, then the error screen with Retry and Quit.

## What changes on the daemon (`lib/event_link.dart`)

`EventLink(baseUrl, {token, retryDelay})` listens to [`/ws/events`](../daemon/events.md) once for the
whole app. It never gives the new state, only what to read again: `changes` is a broadcast stream of
`DaemonChange`, which `SalonApp` hands to the screens.

| `DaemonChange` | Event of the daemon | Who reads again |
|---|---|---|
| `extensions` | `extension.changed` | The Extensions section and the messages about [stopped extensions](extensions.md#a-stopped-extension) (`GET /extensions`) |
| `widgets` | `widget.changed` | The cards of [Home](home-screen.md#reading-again), when it is in sight (`GET /widgets`) |

- **Missed events.** The daemon does not replay them, so everything is read again after each
  connection (its `snapshot`) and after a gap in `seq`. The number of a snapshot is not compared: a
  daemon started again counts from zero.
- The other events are ignored: what plays is known here already, since this app is the player.
- The connection is the one of the [player channel](player-channel.md#connection): `DaemonChannel`
  (`lib/daemon_channel.dart`) connects with the token and reconnects for both.

## Startup and error screens (`lib/daemon_gate.dart`)

`DaemonGate({start, builder, events, onQuit})` sits at the home of `SalonApp` when `SalonApp.start` is set
(`main()` passes `ensureRunning` plus the token update; tests leave it null and get the library at
once). `runApp` happens before the daemon answers, so the window is never empty:

- while `start` runs: a sentence (« Starting the daemon, this takes a few seconds. ») and a progress
  indicator, left out when animations are off ([settings.md](settings.md#reduce-animations));
- when `start` throws `DaemonException`: a full-screen error, with an icon and the title « The daemon
  is not available » in the theme `error` colour, the message of the exception, and two buttons:
  **Retry** (focused, runs `start` again in the same app) and **Quit** (through
  `ServicesBinding.exitApplication`, so the exit hook still stops the daemon). Left and Right move
  between them, Enter activates, and both show the focus of the theme's ring on their edge. The message is announced
  with `announce` (`lib/speech.dart`), because the focus goes to Retry and Orca does not read
  live regions;
- once `start` returns: `builder` (the library).

The texts use the theme roles (`text`, `error` on the `background`): the widget test checks a 4.5:1
contrast for both.

## The daemon command

The command to run, in order (`DaemonLauncher.resolveCommand`):

1. `MEDIAD_COMMAND`, as a whole command line (`--dart-define=MEDIAD_COMMAND=...` first, then the
   environment variable of the same name). It is split on spaces: a path with a space in it needs
   a wrapper script.
2. The `mediad` executable (`mediad.exe` on Windows) in the same folder as the app executable: the
   [installed layout](../ci/packaging.md#layout-of-a-package). Its path is never split, so an
   install folder such as `C:\Program Files\DVL` works (checked on 2026-12-01). This daemon serves
   the phone: it gets `MEDIAD_HOST=0.0.0.0` unless the environment of the app sets `MEDIAD_HOST`
   ([ADR 0007](../adr/0007-packaging-and-daemon-lifecycle.md)).
3. `uv run --directory ../../daemon python -m mediad`, relative to the working directory, which is
   right for `flutter run` from `apps/desktop`.

The daemon inherits the environment of the app (so `TMDB_READ_TOKEN` must be set there; the `.env`
file of the daemon is not loaded by this default command) and its output is forwarded to the console
of the app, if any, without the token.

Its standard input is a pipe that the app keeps open and never writes to, and `MEDIAD_EXIT_WITH_PARENT=1`
is set. `stop()` closes it to ask for a clean stop (step 5 above). When the app process ends in any
way (crash, kill, `flutter run` stopped) the OS closes the pipe and the daemon shuts down by itself,
so no orphan daemon keeps a token that the next launch does not know (which would answer 401
forever). See [the daemon configuration](../daemon/configuration.md).

shortcut: a hot restart keeps the same process, so the pipe stays open and the restarted app finds a
daemon whose token it lost (401). Stop the app instead of hot-restarting when the daemon matters; not
checked yet with the PyInstaller executable.
