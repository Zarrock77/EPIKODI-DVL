# Mobile app: known limits

Part of the [mobile app documentation](README.md).

- shortcut: the reconnection at launch keys a daemon by its id, but the daemon gives none until #357
  is merged (`id` in the mDNS TXT record and in `GET /health`). Until then every daemon is keyed by
  `host:port`: a daemon whose IP changes is "not found" at launch and must be paired again. When #357
  lands: regenerate `packages/api_client`, return the `id` of `Health` in `DaemonConnector.daemonId`
  (`lib/connection/daemon_session.dart`), and learn the id after a pairing by typed or scanned address, so that
  such a daemon is followed too. The TXT `id` is already read by `NsdDaemonDiscovery`.
- QR code scanning is tested with a fake scanner only: **not checked yet** on a real phone against the
  TV's QR code (steps in [run and test](run-and-test.md)).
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
- The manual address is plain HTTP like the rest (no TLS yet). The last paired daemon's address is
  remembered for the reconnection at launch; other daemons paired by hand must be typed again.
- The daemon advertises one address (see the `shortcut:` in `daemon/mediad/api/mdns.py`): it is usable
  from the phone only when bound to `0.0.0.0` or to a LAN address. The pairing screen of the phone
  shows the address it connected to (the PC's LAN address); the "Pair a phone" dialog of the desktop
  app shows the address the app itself uses (`127.0.0.1:8000`), so the two differ in this setup and
  cannot be compared literally. Compare the phone's address with `ipconfig` on the PC.
- The four tabs of the remote are empty states: no playback command yet (#161 to #164).
- shortcut: the "Connected" chip of the status line is static: the token is checked when the remote
  opens, nothing watches the link afterwards; to upgrade with the player state of #162.
