# Desktop app (`apps/desktop`)

## Purpose

The desktop app is the living-room screen of the media center. In this POC it does four things:

- it lists the media found by the daemon, with the details of the focused item, and it can be
  driven with the keyboard only;
- it plays a media item full screen with `media_kit` (libmpv) and a small overlay;
- it registers on the daemon as **the player**: a play command sent to the daemon opens the player
  here, and the position is reported back (protocol in `docs/daemon.md`, "Player channel");
- it starts the daemon itself when none answers, and stops it on exit if it started it;
- it authenticates to the daemon with a local token and shows a pairing code for a phone
  (`docs/adr/0004-pairing-and-authentication.md`).

It is a client of the daemon: it keeps no library data of its own. The daemon remains the single
authority over the library (see `docs/adr/0002-daemon-clients-architecture.md`).

## Files

| File | Role |
|---|---|
| `lib/main.dart` | Entry point: starts the daemon if needed, opens the player channel, builds `SalonApp` (which opens the player on a play command) |
| `lib/daemon_client.dart` | Daemon client interface, HTTP implementation, data models |
| `lib/home_page.dart` | Library screen, connect form, `playableUrl` |
| `lib/player_page.dart` | Full-screen player and the `PlayerOverlay` widget |
| `lib/pairing_dialog.dart` | `PairingDialog`: asks `POST /pairing` and shows the code with its countdown; `focusRing` button style |
| `lib/player_link.dart` | `PlayerLink`: the `/ws/player` connection (commands in, position out), `PlayCommand` |
| `lib/daemon_launcher.dart` | `DaemonLauncher`: starts the daemon when it is not running and stops it on exit |
| `test/home_page_test.dart` | Widget tests of the app and the library screen, with a fake client |
| `test/player_overlay_test.dart` | Widget tests of the overlay, and the `playableUrl` unit test |
| `test/daemon_client_test.dart` | `HttpDaemonClient` with a mocked HTTP client: token header, pairing code, 401 |
| `test/pairing_dialog_test.dart` | The pairing dialog with a fake client |
| `test/player_link_test.dart` | `PlayerLink` against a real WebSocket server on the loopback interface |
| `test/daemon_launcher_test.dart` | `DaemonLauncher` with a fake process starter and a mocked `/health` |

Platform folders (`windows/`, `linux/`) are the standard Flutter runners and are not described here.

## How it works

1. `main()` initializes the Flutter binding and `media_kit`, then asks `DaemonLauncher` to make sure
   a daemon answers (see "Starting the daemon"). A failure is only printed: the library screen then
   shows that the daemon cannot be reached, with Retry. `main()` then starts `PlayerLink`, registers
   an exit hook (`AppLifecycleListener.onExitRequested`: close the link, stop the daemon if the
   launcher started it) and starts `SalonApp` with an `HttpDaemonClient` and the link. The window
   stays empty while the daemon starts (a few seconds with `uv run`).
2. `HomePage` asks the daemon for its sources. Four phases are possible: `loading`,
   `needsSource`, `ready`, `failed`.
   - No source: the connect form is shown.
   - At least one source: the first source is scanned and the library is shown.
   - Daemon unreachable or refused: a message and a Retry button are shown.
3. The library shows a list (left, flex 5) and the details of the focused item (right, flex 6),
   with the TMDB attribution at the bottom.
4. Pressing Enter (or clicking) on an item pushes `PlayerPage`, with the title of the item and a
   URL built by `playableUrl`.
5. `PlayerPage` opens that URL in a `Player` and draws the video with `NoVideoControls`, so the
   only controls are the overlay. Position, duration and playing state come from the player
   streams and are passed to `PlayerOverlay`.
6. When the daemon sends a `play` command, `SalonApp` goes back to the library (`popUntil` first
   route) and pushes a `PlayerPage` for it, so a new command replaces the video that is playing.
   `PlayerPage` reports `position`, `duration` and `playing` to the link on every change of the
   player streams; the link sends one message per second at most (see below).

### Daemon client (`lib/daemon_client.dart`)

Public entry points:

- `abstract class DaemonClient` with `sources()`, `addSource(url, {username, password})`,
  `scan(sourceId)` and `createPairingCode()`. Tests replace it with a fake.
- `class HttpDaemonClient(baseUrl, {token, client})`: the implementation. Each call has a 2-minute
  timeout and sends `Authorization: Bearer <token>` when `token` is not null.
- `class DaemonException`: the only error the screens handle. Its `message` is meant for the user.
- Models: `Source`, `ScanResult`, `MediaItem` (with `label` and `isEpisode`), `Metadata`,
  `PairingCode` (`code`, `expiresIn`).

Routes used (all served by the daemon, see `daemon/mediad/app.py`):

| Method and path | Used by | Notes |
|---|---|---|
| `GET /sources` | `sources()` | Returns `id` and `url` of each source |
| `POST /sources` | `addSource()` | Body: `url`, and `username` / `password` only when not empty. Answers 201 |
| `POST /sources/{id}/scan` | `scan()` | Returns `items`, `errors`, `tmdb` (`ok`, `no_token`, `unavailable`) and `attribution` |
| `POST /pairing` | `createPairingCode()` | Local token only. Returns `code` (6 digits) and `expires_in` (seconds) |

Error handling: a status 401 (missing or wrong token) becomes a message that says to let the app
start the daemon, or to set `MEDIAD_LOCAL_TOKEN` to the token of the daemon that runs. A network failure becomes `Cannot reach the daemon at <base URL>.`. A status 400 or
more returns the `detail` of the response when it is a string, otherwise a generic message with the
status code. Response bodies are decoded as UTF-8 by the client itself, because the daemon sends no
charset.

### Library screen (`lib/home_page.dart`)

- `_Library` shows the notices first (folders that could not be read, TMDB unavailable, no TMDB
  token), each with an icon and text.
- `_MediaTile` is one row per item. The first item is focused at start. Focusing a row selects it and
  scrolls it into view.
- `_Details` shows the poster (if any), the label, the rating, the overview (or "No description
  available.") and the file path.
- A button "Pair a phone" (top right, outlined, with the focus ring) opens `PairingDialog`.
- Only the first source is scanned.

### Player (`lib/player_page.dart`)

- `PlayerPage` owns the `Player` and its `VideoController`, opens the URL in `initState` and disposes
  the player with the page.
- `PlayerOverlay` is stateless and holds the layout: back button and title at the top; play/pause,
  elapsed time, seek bar and total duration at the bottom. The overlay is shown all the time.
- The seek bar is disabled while the duration is unknown (zero).

### Pairing a phone (`lib/pairing_dialog.dart`)

`PairingDialog(client:)` calls `createPairingCode()` when it opens and shows the 6 digits (large,
spaced) and "Valid for N s", counting down every second. The code is single use and valid 120 s
(ADR 0004); when the countdown ends the dialog says "Expired" and offers "New code". A refusal (for
example the 401 message) is written in the dialog, with "New code" to ask again. Close is focused at
start (or New code when there is one); Escape closes the dialog.

Accessibility: the title is a header; the code is spoken digit by digit ("Pairing code: 1 2 3 4 5 6");
the countdown is not read every second (it would be noise): a fixed sentence says how long the code is
valid, and an announcement (`liveRegion`) says when it expired. Buttons use `focusRing`, a 4 px white
side when focused.

### Player channel (`lib/player_link.dart`)

- `PlayerLink(baseUrl, {token, retryDelay})` turns `http(s)://host:port` into `ws(s)://host:port/ws/player`,
  connects with `dart:io` `WebSocket` (no extra dependency) and reconnects every `retryDelay`
  (2 s) when the connection is refused or lost, until `close()`. The daemon may therefore start
  after the app or restart. The handshake carries `Authorization: Bearer <token>`; a refused handshake
  (no or wrong token) is retried like any other failure and nothing is shown to the user.
- `commands` is a broadcast stream of `PlayCommand(url, title)`. Anything else the daemon sends (not
  JSON, unknown `type`, wrong field types) is ignored.
- `report(position, duration, playing)` sends `{"type": "position", "position_ms", "duration_ms", "playing"}`
  only when the whole second or the `playing` flag differs from the last report, and drops it while
  disconnected. After a reconnection the next call is always sent.
- Playback started from the library (Enter on an item) does not report: only a page opened by a
  daemon command does.

### Starting the daemon (`lib/daemon_launcher.dart`)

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
file of the daemon is not loaded by this default command) and its output goes to the console of the
app, if any.

### `playableUrl`

Joins the source URL and the path returned by the scan, encoding each segment, so that
`http://nas:8080/media/` and `/Films/Big Buck Bunny.mkv` give a URL with `%20` for the space.
It is a top-level function in `home_page.dart`, tested in `player_overlay_test.dart`.

## Accessibility choices (implemented)

- Keyboard: arrow keys move the focus in the list, Enter activates it. The first item, the back
  button, the Retry button and the first text field receive the focus at start.
- Visible focus without relying on color: a 4 px white outline on the focused tile (1 px translucent
  white otherwise), and a 4 px white side on the focused player buttons.
- Spoken labels: each tile is a button named with its label and rating (`Semantics`, with its
  selected state); the loading indicator, the posters and the seek bar have labels; the title of the
  player is a header; icon buttons have tooltips, which are their spoken name.
- Warnings are written out as text next to an icon.
- Text is 15 % bigger than the system setting (`main.dart`), applied on top of that setting.
- Posters that fail to load are simply not shown, so the app works offline.

Not done yet: no check with Orca or NVDA (the S0 prototype item), no contrast measurement against
the 4.5:1 rule, no setting to disable animations (the app has no custom animation, but this is not
a feature). The 48 dp touch target rule applies to the mobile app, not here.

## Configuration

| Setting | Where | Default |
|---|---|---|
| Daemon address | `--dart-define=DAEMON_URL=...` (read in `main.dart`) | `http://127.0.0.1:8000` |
| Address proposed by the connect form | `HomePage(defaultSourceUrl:)` | `http://127.0.0.1:8080/media` |
| Command that starts the daemon | `--dart-define=MEDIAD_COMMAND=...`, else environment variable `MEDIAD_COMMAND` | `mediad` next to the app, else `uv run` (see above) |

| Local token of a daemon that already runs | environment variable `MEDIAD_LOCAL_TOKEN` of the app | none (the daemon answers 401) |

The app reads no other environment variable and no file. The token it generates is never logged
or put in a URL.

## How to run

From `apps/desktop` (commands from its README):

```bash
flutter pub get
flutter run -d windows        # or: -d linux (not tested yet)
flutter run -d windows --dart-define=DAEMON_URL=http://192.168.1.10:8000
```

To have a library to show, start the fake WebDAV library and the daemon first, from `daemon/`:

```bash
uv run python scripts/demo_webdav.py
uv run python -m mediad
```

The app starts the daemon itself when none answers on `DAEMON_URL`, so the second command is only
needed to run the daemon by hand (for example to load a `.env`). Closing the window stops a daemon
the app started, and leaves a daemon it found running alone.

## How to test

```bash
flutter analyze
flutter test
```

No network beyond the loopback interface is needed. The tests use a fake `DaemonClient`, and the
posters are not loaded in them.

- `home_page_test.dart` (7 widget tests): the list and the first details; arrow keys; spoken labels
  with rating; notices; the connect form and its success; a refused source keeps the form; an
  unreachable daemon shows a message and Retry works. The library tests run under the Windows
  platform variant.
- `home_page_test.dart` also covers the play command (1 more test): a command opens the player
  page, a second one replaces it, and one back reaches the library. The page is replaced by a
  `Text` through `SalonApp(playerBuilder:)`, because libmpv is not available in tests.
- `daemon_client_test.dart` (2 tests): the Bearer header on every call and the pairing code read from
  the answer; no header without token, and a 401 gives the clear message.
- `pairing_dialog_test.dart` (3 tests): the code, the countdown and the expiry with a new code; the
  refusal message; Close focused at start.
- `home_page_test.dart` has one more test: the "Pair a phone" button opens the dialog.
- `player_link_test.dart` (6 tests, one checks the `Authorization` header received by the server): registration on `/ws/player` and received commands; invalid
  messages ignored; the report sent once per second and at once on pause; reconnection after the
  daemon hangs up; reporting while disconnected does nothing.
- `daemon_launcher_test.dart` (11 tests): reuse of a running daemon (and its token from the
  environment); start with the port and a 64-hex token, wait and stop; a new token on each start; no start for a remote daemon; early exit; no answer in time; missing executable;
  and the three ways to resolve the command.
- `player_overlay_test.dart` (6 tests): title, times and the action matching the state; buttons call
  back and have their names; the back button has the focus and its ring; the seek bar reports the
  chosen position; the seek bar is disabled without duration; `playableUrl` encoding.

The player itself (libmpv) is not covered by tests: only the overlay is, and the reporting in
`PlayerPage` is not (it only forwards the player streams to `PlayerLink.report`). The real
process kill (`taskkill`), the window close hook and the whole chain were checked by hand on
Windows 11 with a debug build: the app started the daemon (through `uv run`), registered as the
player, played a local WAV file started with `POST /player/play` (the daemon then reported
position and `playing: true` through `GET /player`), and closing the window stopped the daemon and
its child processes; a daemon started beforehand was reused and still running after the close.

## Known limits

Notes written in the code (`shortcut:`):

- `lib/daemon_client.dart`: the client is hand-written. It must be replaced by the client generated
  from the OpenAPI schema (`packages/api_client`, issue S0-11).
- `lib/home_page.dart`, `playableUrl`: no credentials are sent to the player, so a protected WebDAV
  source does not play. It must be replaced by the daemon streaming route (ADR 0002).

Limits found by reading the code (not marked in the code yet):

- The player fetches the WebDAV URL itself. ADR 0002 says the player must never access a network
  share directly; this is a POC shortcut to fix with the streaming route.
- No playback resume: the app only reports a position, the daemon does not store it durably.
- A daemon that already runs without `MEDIAD_LOCAL_TOKEN` in the app environment cannot be used: the
  library shows the 401 message, and the player channel retries silently.
- Phones are listed and revoked by the daemon (`GET /devices`, `DELETE /devices/{id}`) but this app has
  no screen for it yet; the pairing button is only on the library screen (not on the connect form).
- `DaemonLauncher` shortcuts (also noted in the code): only a loopback daemon is started;
  `MEDIAD_COMMAND` is split on spaces, so a path with spaces needs a wrapper script; the default
  `uv run` command is relative to the working directory; an app killed from the outside (not through
  the window) leaves the daemon it started running, and the next start reuses it.
- Closing the window is the only exit path checked. The exit hook has no timeout: if the daemon
  cannot be stopped, the app waits for `taskkill`.
- Commands other than `play` (pause, seek, volume, tracks) are not handled, and a command is not
  acknowledged: the daemon answers `200` once the message is sent, not once playback started.
- A response that is not JSON, or does not have the expected shape, is not turned into a
  `DaemonException`: `_load` only catches that type, so the loading indicator can stay on screen.
  A 422 validation error from the daemon (its `detail` is a list) shows the generic message, not the
  reason (for example the hint about putting the login in `username` and `password`).
- Only the first source is scanned, and the library is scanned only at start and after a connection.
  There is no refresh button; Retry is the only way to scan again after a failure.
- Playback errors are not shown: the player error stream is not used.
- Only Windows has been built and run; Linux is untested.
- Not yet checked with a screen reader.
