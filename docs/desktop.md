# Desktop app (`apps/desktop`)

## Purpose

The desktop app is the living-room screen of the media center. In this POC it does two things:

- it lists the media found by the daemon, with the details of the focused item, and it can be
  driven with the keyboard only;
- it plays a media item full screen with `media_kit` (libmpv) and a small overlay.

It is a client of the daemon: it keeps no library data of its own. The daemon remains the single
authority over the library (see `docs/adr/0002-daemon-clients-architecture.md`).

## Files

| File | Role |
|---|---|
| `lib/main.dart` | Entry point: initializes `media_kit`, builds the app with the daemon URL |
| `lib/daemon_client.dart` | Daemon client interface, HTTP implementation, data models |
| `lib/home_page.dart` | Library screen, connect form, `playableUrl` |
| `lib/player_page.dart` | Full-screen player and the `PlayerOverlay` widget |
| `test/home_page_test.dart` | Widget tests of the app and the library screen, with a fake client |
| `test/player_overlay_test.dart` | Widget tests of the overlay, and the `playableUrl` unit test |

Platform folders (`windows/`, `linux/`) are the standard Flutter runners and are not described here.

## How it works

1. `main()` calls `MediaKit.ensureInitialized()` and starts `SalonApp` with an `HttpDaemonClient`
   pointing at the daemon.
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

### Daemon client (`lib/daemon_client.dart`)

Public entry points:

- `abstract class DaemonClient` with `sources()`, `addSource(url, {username, password})` and
  `scan(sourceId)`. Tests replace it with a fake.
- `class HttpDaemonClient(baseUrl, {client})`: the implementation. Each call has a 2-minute timeout.
- `class DaemonException`: the only error the screens handle. Its `message` is meant for the user.
- Models: `Source`, `ScanResult`, `MediaItem` (with `label` and `isEpisode`), `Metadata`.

Routes used (all served by the daemon, see `daemon/mediad/app.py`):

| Method and path | Used by | Notes |
|---|---|---|
| `GET /sources` | `sources()` | Returns `id` and `url` of each source |
| `POST /sources` | `addSource()` | Body: `url`, and `username` / `password` only when not empty. Answers 201 |
| `POST /sources/{id}/scan` | `scan()` | Returns `items`, `errors`, `tmdb` (`ok`, `no_token`, `unavailable`) and `attribution` |

Error handling: a network failure becomes `Cannot reach the daemon at <base URL>.`. A status 400 or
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
- Only the first source returned by the daemon is scanned.

### Player (`lib/player_page.dart`)

- `PlayerPage` owns the `Player` and its `VideoController`, opens the URL in `initState` and disposes
  the player with the page.
- `PlayerOverlay` is stateless and holds the layout: back button and title at the top; play/pause,
  elapsed time, seek bar and total duration at the bottom. The overlay is shown all the time.
- The seek bar is disabled while the duration is unknown (zero).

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

The app reads no environment variable and no file. It sends no token to the daemon yet.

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

The daemon must be running before the app starts: the app does not start it.

## How to test

```bash
flutter analyze
flutter test
```

No network is needed. The tests use a fake `DaemonClient`, and the posters are not loaded in them.

- `home_page_test.dart` (7 widget tests): the list and the first details; arrow keys; spoken labels
  with rating; notices; the connect form and its success; a refused source keeps the form; an
  unreachable daemon shows a message and Retry works. The library tests run under the Windows
  platform variant.
- `player_overlay_test.dart` (6 tests): title, times and the action matching the state; buttons call
  back and have their names; the back button has the focus and its ring; the seek bar reports the
  chosen position; the seek bar is disabled without duration; `playableUrl` encoding.

The player itself (libmpv) is not covered by tests: only the overlay is.

## Known limits

Notes written in the code (`shortcut:`):

- `lib/daemon_client.dart`: the client is hand-written. It must be replaced by the client generated
  from the OpenAPI schema (`packages/api_client`, issue S0-11).
- `lib/home_page.dart`, `playableUrl`: no credentials are sent to the player, so a protected WebDAV
  source does not play. It must be replaced by the daemon streaming route (ADR 0002).

Limits found by reading the code (not marked in the code yet):

- The player fetches the WebDAV URL itself. ADR 0002 says the player must never access a network
  share directly; this is a POC shortcut to fix with the streaming route.
- No daemon start from the app, no local token, no WebSocket, no position report and no playback
  resume. The daemon is started by hand and has no authentication yet.
- A response that is not JSON, or does not have the expected shape, is not turned into a
  `DaemonException`: `_load` only catches that type, so the loading indicator can stay on screen.
  A 422 validation error from the daemon (its `detail` is a list) shows the generic message, not the
  reason (for example the hint about putting the login in `username` and `password`).
- Only the first source is scanned, and the library is scanned only at start and after a connection.
  There is no refresh button; Retry is the only way to scan again after a failure.
- Playback errors are not shown: the player error stream is not used.
- Only Windows has been built and run; Linux is untested.
- Not yet checked with a screen reader.
