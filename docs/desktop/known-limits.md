# Desktop app: known limits

Part of the [desktop app documentation](README.md).

Notes written in the code (`shortcut:`):

- `pubspec.yaml`: `media_kit_video` is overridden by an unmerged fork pinned to a commit
  ([media-kit#1466](https://github.com/media-kit/media-kit/pull/1466)), without which Linux draws
  the video on the CPU. Remove it once a release contains the fix ([playback-measurements.md](playback-measurements.md)).

Limits found by reading the code (not marked in the code yet):

- Playback started by a daemon `play` command opens the URL the daemon sent, without the Bearer
  header (only playback started from the library sends it). If the daemon sends its own stream
  route, it will answer 401 until `PlayerPage` gets the headers there too.
- The streaming route and libmpv with the header were run together by hand on one machine: seeks in a
  1.4 GB file resume in under 0.8 s ([seek-measurements.md](seek-measurements.md)). That was on loopback
  only, not over Wi-Fi or a real NAS, and the tests still only check the URL and the headers the client builds.
- No playback resume: the app only reports a position, the daemon does not store it durably.
- A daemon that already runs without `MEDIAD_LOCAL_TOKEN` in the app environment cannot be used: the
  library shows the 401 message, and the player channel retries silently.
- The pairing and paired-phones buttons are only on the library screen (not on the connect form).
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
- Linux was checked on one machine only (Intel GPU, Hyprland): the 4K bench, and the app with the
  daemon it starts, the library, playback through the stream route, pairing and closing
  ([playback-measurements.md](playback-measurements.md)). On Windows the 4K playback uses
  `d3d11va-copy` (about 42 % of one core): the zero-copy `d3d11va` falls back to software decoding with
  media_kit's ANGLE output, for a reason not investigated.
- Full screen was checked on Windows only; there is no key to leave it (Alt+F4 closes the app).
- Only the cards grow on focus: the buttons get the thick outline without growing.
- The focus look is designed for 3 m but was not checked from a sofa: the keyboard navigation is
  covered by widget tests, not by a hand check on a TV.
- Back on the Home entry of the menu does nothing: the « Quit DVL? » dialog of the specification is
  not built, so the app is closed with Alt+F4 or the window.
- Screen reader: checked with NVDA on Windows and Orca on Linux (list titles only), and NVDA must be
  started before the app ([screen-reader-check.md](screen-reader-check.md)).

## App shell

Notes written in `lib/app_shell.dart` (`shortcut:`):

- The measures of the frame are canvas pixels of the specification, not scaled to the screen height
  (ui-spec 3.1) and not read from the theme: both come with the default theme (#174). On a window
  too short for the menu (under 892 logical pixels, a 1080p screen at 125 % for example) the menu
  scrolls instead of shrinking.
- The product name at the top of the menu is written in the theme font: the DVL symbol and wordmark
  (SVG files in `docs/design/logo/`) come with the default theme.
- Movies shows the POC library until the movie and series grids (#115).

Limits found by reading the code:

- The interface text is in English, like the rest of the app, while the specification asks for
  French (ui-spec, rule 5); translating the whole interface is a separate decision.
- The icons are Material icons standing in for the icon set of the specification.
- Colours and text styles come from the current Material theme (indigo seed), mapped to the closest
  roles of the specification ([app-shell.md](app-shell.md)), until the default theme (#174).
- The header has no profile entry yet (#130), and Up from the content does not reach the header.
- The `navigation` and `main` roles of the menu and of the content were checked in the semantics
  tree, not yet with NVDA or Orca: whether a screen reader announces the section on arrival is a
  hand check of task #282.
- The key hint bar is not read out: the spoken help (« Aide » key) of the specification is not built.
