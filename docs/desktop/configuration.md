# Desktop app: configuration

Part of the [desktop app documentation](README.md).

| Setting | Where | Default |
|---|---|---|
| Daemon address | `--dart-define=DAEMON_URL=...` (read in `main.dart`) | `http://127.0.0.1:8000` |
| Address proposed by the network share form ([sources.md](sources.md)) | `defaultShareUrl` of `LibrarySection` and `SettingsPage` | `http://127.0.0.1:8080/media` |
| Command that starts the daemon | `--dart-define=MEDIAD_COMMAND=...`, else environment variable `MEDIAD_COMMAND` | `mediad` next to the app, else `uv run` (see [daemon-connection.md](daemon-connection.md)) |
| Window instead of full screen (development) | `--dart-define=WINDOWED=true` (read in `main.dart`) | full screen |
| Built-in speech synthesis (no screen reader) | Settings, « Accessibility », saved in `device.json` of the user's configuration folder ([settings.md](settings.md#built-in-speech-setting)); on Linux it needs `spd-say` (speech-dispatcher) | off |
| No animation in the interface | Settings, « Accessibility », « Reduce animations », saved in the same file ([settings.md](settings.md#reduce-animations)); the setting of the system counts too, where Flutter reports it (Linux) | off |
| Local token of a daemon that already runs | environment variable `MEDIAD_LOCAL_TOKEN` of the app | none (the daemon answers 401) |

The app reads no other environment variable and no file, but the daemon it starts **inherits the whole
environment of the app**: `MEDIAD_HOST`, `MEDIAD_MDNS`, `TMDB_READ_TOKEN`... set before `flutter run`
reach the daemon. How a user sets the TMDB token is in
[the user guide](../user/film-information.md). To let a phone reach it, set `MEDIAD_HOST=0.0.0.0` (not a LAN address: the app asks
`127.0.0.1`, see [the daemon configuration](../daemon/configuration.md)). The token it generates is never logged
or put in a URL.
