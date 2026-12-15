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

- `library_section_test.dart` (18 widget tests) and `poster_grid_test.dart` (3 widget tests): see
  [library-and-player.md](library-and-player.md#tests).
  The library tests run under the Windows platform variant, on the 1920 × 1080 canvas
  (`useTvScreen`), with the fake client of `fake_client.dart`, and open a section through the menu.
- `home_section_test.dart` (21 widget tests): see [home-screen.md](home-screen.md#tests).
- `app_shell_test.dart` (20 tests): the app opens on Home with the focus on its entry, then on its
  first poster once it is read, and keeps it on the entry when Home has nothing to focus; Up and Down
  stay in the menu and stop at its ends; every section opens with the arrows and Enter, and Back
  returns to Home, in its content (Movies, Series and Settings with the focus on their first element); Back goes from
  the content to the menu, Right goes back to the focused poster and Left at the edge to the menu; a section keeps its focused element while another one is open; with
  a slow daemon (`SlowClient`), a section loaded late takes the focus only if the user stayed on its
  entry, and Right still goes into it; at 150 % text size the menu scrolls so that the whole ring
  stays in view; the logo is read as « DVL »; Back does nothing on Home; the menu is a named `navigation` region of links with the
  open one selected; the ring is on the focused entry and the open one is bold; a click opens a
  section; the key hint bar follows the focus (no « → » when the open section is not built); the
  built-in speech reads the entries, the open one as selected; a screen reader can read every
  focusable element of each section (`expectReadableFocus`); the clock shows 24 hours and follows
  the minutes.
- `salon_app_test.dart` (4 tests): a play command opens the player page, a second one replaces it,
  and one back reaches the app shell; `SalonApp` reports the volume to the link at start and on each
  change of the level or the mute; a volume command from the phone becomes the volume of the app, is
  reported and is announced with the words of the keyboard; a play command gets the token only for a URL of the daemon. The
  player page is replaced by a `Text` through `SalonApp(playerBuilder:)`, because libmpv is not
  available in tests.
- `series_page_test.dart` (9 tests): see [series-page.md](series-page.md#tests).
- `resume_dialog_test.dart` (11 tests): see [resume-choice.md](resume-choice.md#tests).
- `profile_menu_test.dart` (6 tests): Up from the first menu entry reaches the profile chip, a
  button that opens the profile menu, with the focus on « Switch profile », and Back gives the focus
  back to the chip; Close changes nothing; a switch activates the other profile and reloads Home
  with its own « Continue watching », the focus in it; Back on « Who is watching? » goes back to the
  same profile without asking to quit; « Manage profiles » opens the manage mode, and the header
  follows a rename, then the deletion of the active profile; the speech synthesis of the chip and
  the options.
- `profiles_page_test.dart` (8 tests): the cards, the title announced and the focus on the profile
  used last; an avatar fetched from the daemon with the token, the initial without one; the first
  profile focused on a fresh install; the arrows, the focus look and Enter that opens the home screen
  of that profile; Back that asks « Quit DVL? » with Cancel focused; a refused choice written out and
  announced; Retry when the profiles cannot be read; the speech synthesis of the cards.
- `profile_code_test.dart`: the code asked to leave a child profile, right, wrong, after too many
  attempts and incomplete; Back, Cancel and Backspace; the name, the value and the focus of each box;
  what is hidden and what is read out, with the screen reader and the speech synthesis; adding and
  managing the profiles refused while a child is active; the whole switch with the keys of the phone
  alone, and Home with the rows of the new profile; 150 % text.
- `profile_form_test.dart` (9 tests): a creation with the keys (name, avatar chosen with the arrows,
  « Chosen » written, the credit, the new profile focused); a name refused by the daemon, under the
  field and announced; an empty name; Cancel; the manage mode, a rename with a new avatar and Back out
  of the manage mode; a refused change; a deletion confirmed after a first Cancel; the last profile
  refused; the form without the avatar list.
- `child_profile_form_test.dart`: a child profile created with the arrows and OK (the name typed); two
  codes that differ, or missing; a change and a deletion that ask the present code; a new code, and a
  child that becomes an adult; each refusal next to its row; the manage mode that stops when the
  active profile becomes a child; the role in the menu; the Series grid read again for the child;
  150 % text.
- The tests that open the whole app (`pumpApp` in `fake_client.dart`) choose the active profile on
  « Who is watching? » first. A profile of the fake client has an avatar: its image request goes to
  the test binding, which answers 400 without any network, so the initial is drawn and Flutter
  prints a warning about `HttpClient`.
- `daemon_client_test.dart` (2 tests): the Bearer header on every call and the pairing code read from
  the answer; no header without token, and a 401 gives the clear message.
- `sources_page_test.dart` (15 tests): see [sources.md](sources.md#tests).
- `daemon_client_test.dart` also covers (2 more tests): sources, folders, index progress and
  `DELETE /sources/{id}`; the first reason of a 422 body.
- `pairing_dialog_test.dart` (3 tests): the code, the countdown and the expiry with a new code; the
  refusal message; Close focused at start.
- `daemon_client_test.dart` also covers (8 more tests): the catalogue pages, with the stream URL made
  absolute; the lists newest first and their `added_at`; « continue watching » (a movie and an
  episode, the resume point, the time left) and the `code` of a `409` without an active profile; a series and the episodes of a season read page after page, and an empty page that ends
  them; the stream URL of the tools and the auth headers; `GET /devices`
  and `DELETE /devices/{id}` with the token; the reason of a refused revocation.
- `theme_test.dart`: see [themes.md](themes.md#tests); its text styles and `canvas_test.dart`: see
  [default-theme.md](default-theme.md#tests).
- `settings_page_test.dart` (37 tests): see [settings.md](settings.md#tests).
- `speech_test.dart` (6 tests, one on Windows only) and `device_settings_test.dart` (7 tests): see
  [screen-reader-check.md](screen-reader-check.md#built-in-speech-synthesis) and
  [settings.md](settings.md#built-in-speech-setting).
- `daemon_client_test.dart` also covers the profiles (1 more test): the list, no active profile at
  first (`409` `no_active_profile` read as none), activation, a refused creation with its `code`,
  a change that sends both fields, deletion and the avatars; and the subtitle files of a media (1 more
  test), with their URL made absolute.
- `pairing_dialog_test.dart` also checks the daemon address shown next to the code.
- `player_link_test.dart` (16 tests, against a real WebSocket server on the loopback interface that
  records what each connection receives): registration on `/ws/player` and received commands; the
  `Authorization` header, and a new token after a restart; each playback command (`pause`,
  `resume`, `stop`, `seek`, `volume`, `audio_track`, `subtitles`), the malformed ones dropped; `key`
  commands, an unknown key ignored; `tracks` sent once per change and not after the stop; invalid
  messages ignored; each report sent once (`started`, `position` once per second and after a seek,
  `paused`, `resumed`, `error` with its detail cut to 500 characters, `stopped` with each reason,
  `volume` only when it changes); nothing more from a
  stopped session; a session replaced by a newer media is stopped at its exact last position, then
  sends nothing more; nothing sent while disconnected, then the current state after the
  reconnection, tracks included (the server holds the second connection, so the test does not depend on timing);
  closing the link reports the media as stopped; reconnection after the daemon hangs up.
- `daemon_launcher_test.dart` (11 tests): reuse of a running daemon (and its token from the
  environment); start with the port and a 64-hex token, wait and stop; a new token on each start; no start for a remote daemon; early exit; no answer in time; missing executable;
  and the three ways to resolve the command.
- `reduce_animations_test.dart` (8 tests): see [default-theme.md](default-theme.md#tests).
- `focus_navigation_test.dart` (10 tests): Tab follows the reading order and goes on to the profile
  chip and the menu at the end of the grid; Escape, Browser Back and Backspace close the pairing dialog of Settings and
  give the focus back to its row; Back leaves a player opened by a play command for the poster that
  had the focus, then goes from the grid to the menu;
  in a text field Backspace deletes, Up and Down leave, Escape still goes back; in the player Up goes from
  Play/Pause to the seek bar, Right there seeks 10 seconds, Down goes back; the focused card has the outline of the ring's width and grows; its growth is instant with
  animations off; a held Enter opens a dialog and stays in it, a held Back goes back once, and in a text field
  Space and Backspace keep repeating. Full screen is not covered (native window, see
  [keyboard-navigation.md](keyboard-navigation.md)).
- `remote_keys_test.dart` (6 tests): the keys of the phone's remote, through a fake link: every key
  but Home has a keyboard key; Down and Up move the focus on the home screen as the arrows do; OK opens
  the pairing dialog of Settings and presses its Close button, Back closes it, each time with the focus
  back on its row; Home closes the player and opens Home; in the player, Up and Right reach and move
  the seek bar and keep the overlay shown, and Play/Pause plays and shows the hidden overlay; a key
  never types into a text field, and Down leaves it.
- `player_overlay_test.dart` (16 tests, on the 1920 × 1080 canvas): title, elapsed and remaining
  times, volume and the actions matching the state; each control calls back and has its name; Play/Pause
  has the focus at start with its ring; Tab follows the reading order; Left and Right on the seek bar
  move 10 seconds within the video; `+`, `-`, `M`, the Play/Pause media key and Menu; the volume stays between
  0 and 100; the announcements; the seek bar is a slider with its values; a click on it; nothing
  happens while the duration is unknown; `PlayerVolume` clamps and turns the sound back on; the
  subtitles sit above the seek bar while the overlay is shown, at the bottom margin in their box
  when it is hidden, and are not drawn without a line nor read by the screen reader.
- `auto_hide_overlay_test.dart` (14 tests, the overlay in `AutoHideOverlay` on a page pushed over a
  « Library » page, with the keys of the app; the clock is the fake one of the widget tests): hidden
  5 s after the start with a 150 ms fade; any key restarts the delay, also Right taken by the seek bar;
  shown, neither Up past « Leave playback » nor Tab round the controls reaches the hidden node; hidden, Enter, Right and `M` only show it and Play/Pause gets the focus back; hidden, the Play/Pause
  key also plays or pauses; it stays while paused or loading and comes back on a pause; it never
  hides by itself with `accessibleNavigation`, with semantics on, or with animations off; the first
  Back hides it and the second one leaves; with animations off Back hides it at once, and the hidden
  overlay is read as « Player controls hidden… »; a mouse move or a click only shows it; Menu opens
  the track panel in 2 presses from a hidden overlay, the overlay stays under the panel, and Back gives
  the focus back to Play/Pause. The tests that expect it to hide run with `semanticsEnabled: false`
  (on, it never hides).
- `track_panel_test.dart` (21 tests, the panel over a page): language names from ISO 639 codes, the
  channels, the titles that say audio description, the words of the audio rows, of the embedded
  subtitles and of the files, and which subtitles are shown; the subtitles column in its order, with
  the check, the `selected` state and the focus on what is shown (« Off » when nothing is); a subtitle
  choice and « Off » call back and are announced; the panel follows libmpv; the audio rows, Right from
  the subtitles to them, a choice that calls back, moves the check and is announced; audio
  descriptions marked from the flag or the title; no audio track; Back gives the focus back to its
  button.
- `playback_error_view_test.dart` (4 tests, on the 1920 × 1080 canvas in the app theme): the title
  (a heading, with the alert icon) and what to do, announced once and assertively; « Back to the
  library » focused, named as a button, and Enter leaves; the focus moves to it when the view
  replaces the overlay; 4.5:1 for the texts and 3:1 for the error edge.
- `playback_failure_test.dart` (9 tests, plain `test`s: the widget test binding would replace
  `HttpClient` with one that answers 400): each status of the stream gives its cause; the request
  asks for one byte with the same headers; no answer within the timeout, and a refused connection,
  give « does not answer »; an answer slower than the connection timeout (the daemon's late `502`)
  is still read; `http://` is not a valid address; a file path and a `file://` URI are looked up on
  the disk; an error means « cannot be opened » only before the tracks or the duration are known (the
  VP8 case and the WebM with no duration of [format-checks.md](format-checks.md), a song with one
  audio track); the codes are distinct and short enough for the daemon.
- `playback_monitor_test.dart` (9 tests, plain `test`s; the player state is set by the test, the
  diagnosis is a fake except for `http://`, the link talks to a real WebSocket server on the loopback
  interface): `started` once the player plays, then `position`, `paused` and `stopped` `ended`; an
  error before the media opened stops the player, asks the cause once with the page's URL and headers,
  and reports `error` then `stopped` `error`, then nothing more; errors once the tracks are listed (the
  WebM with no duration) change nothing; `http://` reports `invalid_url`; leaving during the diagnosis
  gives `stopped` `error` and drops the late cause; closing gives the exact position, then nothing
  more; with no link, the failure is still shown; the tracks kept until the media plays, then sent
  after `started` and on each change of the selection, without libmpv's `auto` and `no`; the tracks cut
  to what the daemon accepts.
- `player_commands_test.dart` (2 tests, with a fake of media_kit's `Player`): pause, resume, seek,
  each track command and stop act on the player, and each is announced with the words of its key; a
  track libmpv does not list, its `auto` and `no`, and the volume are left alone.

MP4, MKV and WebM playback is checked by hand with `tool/format_check.dart`
([format-checks.md](format-checks.md)), and the scrolling of a grid of 1000 movies with
`tool/grid_bench.dart` ([grid-measurements.md](grid-measurements.md)).

The player itself (libmpv) is not covered by tests. What the page decides from it is
(`PlaybackMonitor`), but not the page's own wiring: which player streams reach the monitor, the
pause and resume commands applied to the player, and the return to the library at the end of a
media. The real
process kill (`taskkill`), the window close hook and the whole chain were checked by hand on
Windows 11 with a debug build: the app started the daemon (through `uv run`), registered as the
player, played a local WAV file started with `POST /player/play` (the daemon then reported
position and `playing: true` through `GET /player`), and closing the window stopped the daemon and
its child processes; a daemon started beforehand was reused and still running after the close.
On 2026-10-26, with a real 1080p film: `POST /player/pause` froze the reported position with
`playing: false`, and `POST /player/resume` moved it on with `playing: true`.

On 2026-11-25, with a windowed debug build on Windows 10 and the daemon of the real-time state pull
request (#331) started beforehand with a known token: once registered, `GET /player` gave the volume
(`100`, not muted) before anything played. `POST /player/play` with a demo film (a file path) gave
`media_id: null`, the title, `kind: video` and the position moving by one second, with the duration
once known (`634533`). Pause froze it with `playing: false`, resume moved it on. Muting in the app
changed `volume.muted`; leaving the player, and a second play command, gave `playback.stopped` with
the reason `stopped` on `/ws/events`. After the daemon was killed and started again, the link
reconnected and sent the volume again; the video had been closed by the daemon stop
([daemon-connection.md](daemon-connection.md#startup-and-error-screens-libdaemon_gatedart)), so
nothing played any more. Not checked by hand: a
library item (Enter on it), the end of a media (`ended`).

Playback errors were measured on 2026-11-25 with a throwaway build that opened each failing case in
a media_kit player and logged what it reported (table in
[playback.md](playback.md#when-a-media-cannot-be-played)). Then, with
the same windowed build and daemon as above, play commands for a text file renamed `.mkv`, a missing
file and a missing path on the stream route each showed the error view (title, what to do, « Back
to the library » focused, as seen on a screenshot for the first one), and `/ws/events` received
`playback.started`, `playback.error` (`unsupported_format`, `not_found`, `not_found`, with libmpv's
text) and `playback.stopped` with the reason `error`. Not checked by hand: the return to the library
at the end of a media, the daemon stopped during a playback, NVDA reading the message, Linux.

On 2026-11-26, after the review fixes and `PlaybackMonitor`, with a windowed debug build on Windows
10 and the daemon of #331, play commands sent one after the other: `03 - Llamigos.webm` played, and
pause and resume gave `playback.paused` and `playback.resumed`. Each command that replaced a video
gave `playback.stopped` `stopped` at an exact position (`6757`, `4882`), and the WebM with no
`Duration` element played (its duration estimated by libmpv, growing while it plays). A text file
renamed `.mkv` and an empty file gave `unsupported_format`. `http://` gave `invalid_url` after
about 5 s (libmpv's own connection error), then `GET /player` had no media. Not checked by hand: what
the screen showed (the focus with the arrows and Tab, the error view), and the share that does not
answer.

The automatic hiding of the overlay relies on Flutter's semantics being off when no screen reader
runs: on 2026-11-25 a throwaway Windows build (Windows 10, no screen reader process) printed
`semanticsEnabled`, `accessibleNavigation` and `disableAnimations` all false 1, 3 and 6 s after
start. The hiding itself was not checked by hand with a real video, nor with NVDA running.
