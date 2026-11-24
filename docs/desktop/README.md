# Desktop app (`apps/desktop`)

## Purpose

The desktop app is the living-room screen of the media center. In this POC it does eight things:

- it starts full screen, and every screen is driven with the arrows, Enter and Back (no mouse);
- it opens on the app shell: a menu of the sections, a header with the clock, and the open section
  ([app-shell.md](app-shell.md));
- it lists the media found by the daemon, with the details of the focused item (the Movies section);
- it plays a media item full screen with `media_kit` (libmpv) and a small overlay;
- it registers on the daemon as **the player**: a play command sent to the daemon opens the player
  here, and the position is reported back (protocol in [the daemon's player channel](../daemon/player-channel.md));
- it starts the daemon itself when none answers, and stops it on exit if it started it;
- it authenticates to the daemon with a local token, shows a pairing code for a phone (with the
  daemon address) and lists / revokes the paired phones
  (`docs/adr/0004-pairing-and-authentication.md`);
- it plays media through the daemon streaming route, never straight from the WebDAV share (ADR 0002).

It is a client of the daemon: it keeps no library data of its own. The daemon remains the single
authority over the library (see `docs/adr/0002-daemon-clients-architecture.md`).

## Files

| File | Role |
|---|---|
| `lib/main.dart` | Entry point: starts the daemon if needed, opens the player channel, builds `SalonApp` (which opens the player on a play command) |
| `lib/daemon_client.dart` | Daemon client interface, implementation on the generated API client, data models |
| `lib/app_shell.dart` | `AppShell`: the menu, the header, the open section and the key hint bar; `ShellSection` |
| `lib/home_page.dart` | Library screen (the Movies section for now), connect form |
| `lib/focus_navigation.dart` | `FocusNavigation`: the keys shared by every screen (Back, arrows out of text fields and sliders), `BackIntent`, `BackAction` |
| `lib/focus_style.dart` | The focus look: `FocusRing` (the ring of the specification), `FocusableCard` (outline and growth) and the `focusRing` button style |
| `lib/player_page.dart` | Full-screen player and the `PlayerOverlay` widget |
| `lib/pairing_dialog.dart` | `PairingDialog`: asks `POST /pairing` and shows the code with its countdown and the daemon address |
| `lib/devices_dialog.dart` | `DevicesDialog`: lists `GET /devices`, revokes a phone (`DELETE /devices/{id}`) after a confirmation |
| `lib/player_link.dart` | `PlayerLink`: the `/ws/player` connection (play, pause and resume commands in, position out), `PlayCommand` |
| `lib/daemon_launcher.dart` | `DaemonLauncher`: starts the daemon when it is not running and stops it on exit |
| `tool/seek_bench.dart` | Seek benchmark over the daemon stream route, run by hand (see [seek-measurements.md](seek-measurements.md)) |
| `tool/playback_bench.dart` | 4K full-screen playback under `PlayerOverlay`, prints the rendering path and the decoder, run by hand (see [playback-measurements.md](playback-measurements.md)) |
| `test/app_shell_test.dart` | Widget tests of the app shell: menu keys, sections, focus memory, semantics, key hints, clock |
| `test/home_page_test.dart` | Widget tests of the app and the library screen, with a fake client |
| `test/player_overlay_test.dart` | Widget tests of the overlay |
| `test/focus_navigation_test.dart` | Widget tests of the keyboard navigation and of the focus look |
| `test/daemon_client_test.dart` | `HttpDaemonClient` with a fake Dio adapter: token header, pairing code, 401, stream URL, devices |
| `test/pairing_dialog_test.dart` | The pairing dialog with a fake client |
| `test/devices_dialog_test.dart` | The paired phones dialog with a fake client |
| `test/player_link_test.dart` | `PlayerLink` against a real WebSocket server on the loopback interface |
| `test/daemon_launcher_test.dart` | `DaemonLauncher` with a fake process starter and a mocked `/health` |

Platform folders (`windows/`, `linux/`) are the standard Flutter runners and are not described here.

## How it works

1. `main()` initializes the Flutter binding and `media_kit`, then asks `DaemonLauncher` to make sure
   a daemon answers (see [daemon-connection.md](daemon-connection.md)). A failure is only printed: the library screen then
   shows that the daemon cannot be reached, with Retry. `main()` then starts `PlayerLink`, registers
   an exit hook (`AppLifecycleListener.onExitRequested`: close the link, stop the daemon if the
   launcher started it) and starts `SalonApp` with an `HttpDaemonClient` and the link. The window
   stays empty while the daemon starts (a few seconds with `uv run`), then turns full screen
   ([keyboard-navigation.md](keyboard-navigation.md)).
2. `SalonApp` opens `AppShell` on Home, with the focus on its menu entry ([app-shell.md](app-shell.md)).
   The library below is the Movies section: it is built when Movies is opened for the first time.
3. `HomePage` asks the daemon for its sources. Four phases are possible: `loading`,
   `needsSource`, `ready`, `failed`.
   - No source: the connect form is shown.
   - At least one source: the first source is scanned and the library is shown.
   - Daemon unreachable or refused: a message and a Retry button are shown.
4. The library shows a list (left, flex 5) and the details of the focused item (right, flex 6),
   with the TMDB attribution at the bottom.
5. Pressing Enter (or clicking) on an item pushes `PlayerPage`, with the title of the item and a
   daemon streaming URL (`DaemonClient.streamUrl`) and the Bearer header (`authHeaders`).
6. `PlayerPage` opens that URL in a `Player` (`Media(url, httpHeaders:)`) and draws the video with `NoVideoControls`, so the
   only controls are the overlay. Position, duration and playing state come from the player
   streams and are passed to `PlayerOverlay`.
7. When the daemon sends a `play` command, `SalonApp` goes back to the app shell (`popUntil` first
   route) and pushes a `PlayerPage` for it, so a new command replaces the video that is playing.
   `PlayerPage` reports `position`, `duration` and `playing` to the link on every change of the
   player streams; the link sends one message per second at most (see [library-and-player.md](library-and-player.md)).

## Pages

| Page | What is in it |
|---|---|
| [app-shell.md](app-shell.md) | The frame of every screen: menu, header, sections, keys, focus memory, key hint bar |
| [daemon-connection.md](daemon-connection.md) | The HTTP client and how the app starts and stops its daemon |
| [library-and-player.md](library-and-player.md) | Library screen, player, playback through the daemon, player channel |
| [pairing.md](pairing.md) | Pairing a phone and revoking paired phones |
| [keyboard-navigation.md](keyboard-navigation.md) | Keys, the shared focus manager, the focus look, full screen |
| [accessibility.md](accessibility.md) | What is implemented, rules for new widgets |
| [configuration.md](configuration.md) | Defines and environment variables |
| [run-and-test.md](run-and-test.md) | How to run the app and how to test it |
| [seek-measurements.md](seek-measurements.md) | Seek benchmark of `media_kit` over the daemon stream route: method, numbers, how to reproduce |
| [playback-measurements.md](playback-measurements.md) | 4K full-screen playback with the overlay: hardware decoding, CPU and RAM, the Linux rendering fix |
| [screen-reader-check.md](screen-reader-check.md) | NVDA check on Windows and Orca check on Linux (S0 prototype): protocol, results, defects fixed, solution chosen |
| [known-limits.md](known-limits.md) | Shortcuts and what is not verified |
