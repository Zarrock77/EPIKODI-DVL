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
  error screen says that it refuses our token (it is checked once, on `GET /sources`), and the
  player channel retries silently.
- The pairing and paired-phones buttons are only on the library screen (not on the empty library).
- `sources_page.dart` (`shortcut:`): the sources page is a page of its own opened from the library,
  not yet the "Sources" section of the administration settings, which need the app shell (#282).
- The sources page and the folder picker are in English, like the rest of the app, while
  `docs/design/ui-spec.md` asks for a French interface; their focus ring is the current 4 px one of
  `focus_style.dart`, not the 5 px ring 6 px away of the spec. The built-in speech synthesis
  (`SPEECH=true`) reads only the library items, not the folder rows.
- A local source is named after its folder; there is no field to rename it, nor to name a share
  (named after its host).
- `DaemonLauncher` shortcuts (also noted in the code): only a loopback daemon is started;
  `MEDIAD_COMMAND` is split on spaces, so a path with spaces needs a wrapper script; the default
  `uv run` command is relative to the working directory; an app killed from the outside (not through
  the window) leaves the daemon it started running, and the next start reuses it.
- Closing the window is the only exit path checked. The exit hook gives up after 5 s (closing the
  link and stopping the daemon): a daemon that could not be killed then quits by itself once our
  stdin pipe closes, which was not checked by hand.
- Restart after a crash: checked by hand once on Windows with the default `uv run` command (the
  Python process killed with `taskkill /F`: a new daemon process answered, `GET /sources` was
  accepted with the new token and the player channel reconnected 2 s after), not on Linux, not with
  `mediad.exe`. NVDA reads the notice, twice ([screen-reader-check.md](screen-reader-check.md)).
  Killing only `uv.exe` may leave its Python child holding the port: the restarts then fail with a
  message that names the port, as the child refuses the new token.
- A reused daemon is checked every 5 s only, and a daemon of ours that hangs without exiting is not
  detected (only its exit is watched). A video that was playing is closed by a restart, not resumed.
- The startup error tells the exit codes `2` and `1` apart, but `1` is also the code of any
  uncaught Python error (and `uv` uses `2` for its own errors): the quoted last line is then the
  real reason.
- The startup and error screens use the seeded Material theme of the app, not the Veillée tokens
  of `docs/design/ui-spec.md` (true of every screen today), and the buttons keep the 4 px outline
  of `focus_style.dart`.
- Commands other than `play` (pause, seek, volume, tracks) are not handled, and a command is not
  acknowledged: the daemon answers `200` once the message is sent, not once playback started.
- A response that is not JSON, or does not have the expected shape, is not turned into a
  `DaemonException`: `_load` only catches that type, so the loading indicator can stay on screen.
- The library is a live scan of every source (`POST /sources/{id}/scan`), not the index the daemon
  keeps: it is scanned at start, after a source is added and on return from the sources page, one
  source after the other, so a slow share delays the whole list. There is no refresh button.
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
- Back on the library does nothing: « Quit DVL? » is only asked on « Who is watching? », the first
  screen.
- Screen reader: checked with NVDA on Windows and Orca on Linux (list titles only), and NVDA must be
  started before the app ([screen-reader-check.md](screen-reader-check.md)).

## Profiles

[profiles.md](profiles.md), user story #130.

- `profile_form.dart` (`shortcut:`): the name is typed in a plain text field, so it needs a physical
  keyboard. The on-screen keyboard driven by the arrows comes with #117.
- The home screen has no profile entry yet: to switch profile or open the manage mode once a profile
  is chosen, the app has to be started again. The header entry and its menu come with #303, on top of
  the app shell (#282).
- The library is the same for every profile: what is kept per profile (progress, history, settings)
  is not shown yet (#285, #123).
- The interface specification gives no measures for screen T01: the cards use the existing
  `FocusableCard` (its 4 px outline, not the 5 px ring 6 px away of the spec), a 96 avatar and a
  180 wide content (a poster in a row), the seeded Material theme and English texts, like the other
  screens.
- After a restart of the daemon the app goes back to « Who is watching? », with the focus on the
  active profile, even from the library.
- A play command sent by the phone while « Who is watching? » is shown opens the player above it,
  for the profile that is active on the daemon.
- The avatar images are fetched again at each start (no disk cache), from the daemon on the same
  machine; an image that cannot be loaded shows the initial.
- Not checked by hand with NVDA or Orca yet, nor on a TV.
