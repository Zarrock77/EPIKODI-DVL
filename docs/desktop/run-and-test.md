# Desktop app: run and test

Part of the [desktop app documentation](README.md).

## How to run

From `apps/desktop` (commands from its README):

```bash
flutter pub get
flutter run -d windows        # or: -d linux
flutter run -d windows --dart-define=DAEMON_URL=http://192.168.1.10:8000
flutter run -d windows --dart-define=WINDOWED=true   # a window instead of full screen
```

On Linux the build needs libmpv and the GTK toolchain (Debian/Ubuntu: `clang cmake ninja-build
pkg-config libgtk-3-dev libmpv-dev`). It was built and run on Arch Linux (Hyprland) on 2026-10-26: the 4K
playback bench, and the app with the daemon it starts, the library, playback, pairing and closing
([playback-measurements.md](playback-measurements.md)).

On Windows, a build from a deep folder (a git worktree for example) can fail with
`error C1083: Impossible d'ouvrir le fichier include : 'include/media_kit_libs_windows_video/...'`
although the file exists: the path is over the 260-character limit of MSVC. Map the repository to a
drive letter and build from there: `subst W: <repository root>`, then `flutter clean` and the build
from `W:\apps\desktop` (`subst W: /D` removes the drive).

To have a library to show (20 films and 3 episodes, the list used for the screen reader check),
start the fake WebDAV library and the daemon first, from `daemon/`:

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
  with rating; notices; the empty library offers "Add a source" and the WebDAV form adds a share; a refused share
  keeps the form; every source is scanned and a failing one is written out; an unreachable daemon shows a message and Retry works. The library tests run under the Windows
  platform variant.
- `home_page_test.dart` also covers the screen reader list (2 more tests): the arrow keys reach the
  last of 20 movies, which scrolls into view; the focused tile is flagged focused and selected in
  the semantics tree, and the flags move with the focus.
- `home_page_test.dart` also covers the play command (1 more test): a command opens the player
  page, a second one replaces it, and one back reaches the library. The page is replaced by a
  `Text` through `SalonApp(playerBuilder:)`, because libmpv is not available in tests.
- `profiles_page_test.dart` (8 tests): the cards, the title announced and the focus on the profile
  used last; an avatar fetched from the daemon with the token, the initial without one; the first
  profile focused on a fresh install; the arrows, the focus look and Enter that opens the home screen
  of that profile; Back that asks « Quit DVL? » with Cancel focused; a refused choice written out and
  announced; Retry when the profiles cannot be read; the speech synthesis of the cards.
- `profile_form_test.dart` (9 tests): a creation with the keys (name, avatar chosen with the arrows,
  « Chosen » written, the credit, the new profile focused); a name refused by the daemon, under the
  field and announced; an empty name; Cancel; the manage mode, a rename with a new avatar and Back out
  of the manage mode; a refused change; a deletion confirmed after a first Cancel; the last profile
  refused; the form without the avatar list.
- The tests that open the whole app (`pumpApp` in `home_page_test.dart`) choose the active profile on
  « Who is watching? » first. A profile of the fake client has an avatar: its image request goes to
  the test binding, which answers 400 without any network, so the initial is drawn and Flutter
  prints a warning about `HttpClient`.
- `daemon_client_test.dart` (2 tests): the Bearer header on every call and the pairing code read from
  the answer; no header without token, and a 401 gives the clear message.
- `sources_page_test.dart` (7 tests): see [sources.md](sources.md#tests).
- `daemon_client_test.dart` also covers (2 more tests): sources, folders, index progress and
  `DELETE /sources/{id}`; the first reason of a 422 body.
- `pairing_dialog_test.dart` (3 tests): the code, the countdown and the expiry with a new code; the
  refusal message; Close focused at start.
- `home_page_test.dart` has two more tests: the "Pair a phone" and "Paired phones" buttons open their dialogs.
- `devices_dialog_test.dart` (4 tests): the list, the confirmation (cancel keeps the phone, confirm
  revokes it and says so); the empty list; the refusal message and Retry; Close focused with a visible ring.
- `daemon_client_test.dart` also covers (3 more tests): the stream URL and the auth headers; `GET /devices`
  and `DELETE /devices/{id}` with the token; the reason of a refused revocation.
- `daemon_client_test.dart` also covers the profiles (1 more test): the list, no active profile at
  first (`409` `no_active_profile` read as none), activation, a refused creation with its `code`,
  a change that sends both fields, deletion and the avatars.
- `pairing_dialog_test.dart` also checks the daemon address shown next to the code.
- `player_link_test.dart` (7 tests, one checks the `Authorization` header received by the server): registration on `/ws/player` and received commands; `pause` and `resume` commands; invalid
  messages ignored; the report sent once per second and at once on pause; reconnection after the
  daemon hangs up; reporting while disconnected does nothing.
- `daemon_launcher_test.dart` (11 tests): reuse of a running daemon (and its token from the
  environment); start with the port and a 64-hex token, wait and stop; a new token on each start; no start for a remote daemon; early exit; no answer in time; missing executable;
  and the three ways to resolve the command.
- `focus_navigation_test.dart` (8 tests): Up goes from the list to the buttons, Right between them,
  Down back to the list, and the focus stays where there is nothing; Tab follows the reading order;
  Escape, Browser Back and Backspace close a dialog and give the focus back to its button; Back leaves
  a player opened by a play command for the item that had the focus, and does nothing on the library;
  in a text field Backspace deletes, Up and Down leave, Escape still goes back; on the seek bar Left and
  Right seek, Up leaves; the focused card has the 4 px outline and grows; its growth is instant with
  animations off. Full screen is not covered (native window, see
  [keyboard-navigation.md](keyboard-navigation.md)).
- `player_overlay_test.dart` (5 tests): title, times and the action matching the state; buttons call
  back and have their names; the back button has the focus and its ring; the seek bar reports the
  chosen position; the seek bar is disabled without duration.

The player itself (libmpv) is not covered by tests: only the overlay is, and the reporting in
`PlayerPage` is not (it only forwards the player streams to `PlayerLink.report`). The real
process kill (`taskkill`), the window close hook and the whole chain were checked by hand on
Windows 11 with a debug build: the app started the daemon (through `uv run`), registered as the
player, played a local WAV file started with `POST /player/play` (the daemon then reported
position and `playing: true` through `GET /player`), and closing the window stopped the daemon and
its child processes; a daemon started beforehand was reused and still running after the close.
On 2026-10-26, with a real 1080p film: `POST /player/pause` froze the reported position with
`playing: false`, and `POST /player/resume` moved it on with `playing: true`.
