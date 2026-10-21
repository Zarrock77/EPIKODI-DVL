# salon_desktop: desktop app POC

Living-room app (see ADR 0001 and 0002). This first slice shows the library found by the daemon:
a list on the left, the details of the focused item on the right, all reachable with the arrow
keys and Enter. It does not play anything yet (`media_kit` comes next).

## Run

Requirements: [Flutter](https://docs.flutter.dev/get-started/install) (stable) with Windows or Linux desktop support.

```bash
# 1. a fake WebDAV library, and the daemon (two terminals, from ../../daemon)
uv run python scripts/demo_webdav.py
uv run python -m mediad

# 2. the app (from this folder)
flutter pub get
flutter run -d windows        # or: -d linux
```

On the first start the app asks for a source: keep the proposed address
(`http://127.0.0.1:8080/media`) and press Connect. To use another daemon address:
`flutter run -d windows --dart-define=DAEMON_URL=http://192.168.1.10:8000`.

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
