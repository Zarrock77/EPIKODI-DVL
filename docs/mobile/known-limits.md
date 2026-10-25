# Mobile app: known limits

Part of the [mobile app documentation](README.md).

- shortcut: the `/pair` and `/sources` calls are hand-written HTTP requests, to be replaced by the
  generated `packages/api_client` once it exists.
- shortcut: the token is keyed by `host:port`, so a daemon whose IP changes must be paired again;
  to upgrade with a stable daemon id from the discovery.
- ADR 0004 gives no status for a wrong versus an expired code, so both are one message. The app
  treats 401 and 403 on `/pair` as "code refused".
- Verified: offline tests, `flutter analyze` and `flutter build apk --debug` succeed. The earlier
  discovery check ran on a Samsung Galaxy S8. **Not verified**: pairing against the real daemon and
  on a phone, the Android Keystore storage on a device, other phones or networks, the release build.
- Android emulators sit behind a virtual network: do not count on discovery there, use the manual
  address (`10.0.2.2:8000`). On 2026-10-25 the emulator's list did show a "Media daemon" row, but
  at `127.0.0.1:8000`, the address the daemon advertises when bound to loopback; from the emulator
  that address is the emulator itself, so that row is not usable (not tapped to confirm). Why the
  emulator saw an advertisement at all was not investigated.
- The manual address is plain HTTP like the rest (no TLS yet) and is not remembered between launches:
  the paired token is, but the address has to be typed again if discovery does not list the daemon.
- The daemon advertises its bind address as is (see the `shortcut:` in `daemon/mediad/mdns.py`), so
  it is discoverable from the phone only when bound to a LAN address.
- The sources are only listed: no playback command yet, and no persistence of the chosen daemon.
