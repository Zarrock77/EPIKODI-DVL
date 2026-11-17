# salon_desktop: desktop app POC

Living-room app (see ADR 0001 and 0002). This first slice shows the library found by the daemon:
a list on the left, the details of the focused item on the right, all reachable with the arrow
keys and Enter, and plays it with `media_kit`. It also registers on the daemon as the player, so a
play command sent to the daemon (`POST /player/play`) starts playback here, and it starts the daemon
itself when none answers.

## Run

Requirements: [Flutter](https://docs.flutter.dev/get-started/install) (stable) with Windows or Linux desktop support.

```bash
# 1. a fake WebDAV library (from ../../daemon)
uv run python scripts/demo_webdav.py

# 2. the app (from this folder); it starts the daemon with `uv run` if none is running
flutter pub get
flutter run -d windows        # or: -d linux
```

The app starts full screen (Alt+F4 closes it); `--dart-define=WINDOWED=true` keeps a window. The
arrows, Enter and Escape (Back) drive every screen.

On the first start the app asks for a source: keep the proposed address
(`http://127.0.0.1:8080/media`) and press Connect. To use another daemon address:
`flutter run -d windows --dart-define=DAEMON_URL=http://192.168.1.10:8000` (a daemon on another
machine is never started by the app, and one already running keeps its own token: start the app with the
same `MEDIAD_LOCAL_TOKEN` in its environment). To start the daemon some other way, set `MEDIAD_COMMAND`
(environment variable or `--dart-define`), see `docs/desktop/configuration.md`.

## Tests

```bash
flutter analyze
flutter test      # widget tests with a fake daemon, no network needed
```

## Notes

- The daemon client in `lib/daemon_client.dart` is hand-written for now. It will be replaced by the
  client generated from the OpenAPI schema (`packages/api_client`).
- Accessibility already in place: full keyboard navigation, a thick focus outline that does not rely on
  color, spoken labels on every item, warnings written out with an icon, text size that follows the system
  setting. Not yet checked with a screen reader (Orca, NVDA): that is part of the S0 prototype.
- Only Windows has been built and run so far; Linux is untested.
