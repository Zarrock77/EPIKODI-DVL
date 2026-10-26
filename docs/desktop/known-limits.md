# Desktop app: known limits

Part of the [desktop app documentation](README.md).

Notes written in the code (`shortcut:`):

- `lib/daemon_client.dart`: the client is hand-written. It must be replaced by the client generated
  from the OpenAPI schema (`packages/api_client`, issue S0-11).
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
- On Linux only the 4K playback bench has been run (one machine, Intel GPU, Hyprland); the app with
  the daemon, the library and the pairing is built but untested there. On Windows the 4K playback
  uses `d3d11va-copy` (about 61 % of one core): the copy mode was not investigated.
- Not yet checked with a screen reader.
