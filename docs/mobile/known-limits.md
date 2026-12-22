# Mobile app: known limits

Part of the [mobile app documentation](README.md).

- A daemon too old to give an id (built before pull request #418) is keyed by `host:port`: if its IP changes it is
  "not found" at launch and must be paired again.
- shortcut: a daemon found at a new address is trusted once the user compares that address with the
  one on the TV, the same check as before pairing (ADR 0004); nothing proves it is the paired daemon.
  To upgrade: a challenge the daemon signs with the device token, so the phone checks it without
  sending the token (a new daemon route, and an ADR).
- The reconnection by id after an IP change is tested with fakes only: **not checked yet** on a real
  network (steps in [run and test](run-and-test.md)).
- QR code scanning is tested with a fake scanner only: **not checked yet** on a real phone against the
  TV's QR code (steps in [run and test](run-and-test.md)).
- ADR 0004 gives no status for a wrong versus an expired code, so both are one message. The app
  treats 401 and 403 on `/pair` as "code refused".
- Verified: offline tests, `flutter analyze` and `flutter build apk --debug` succeed. On 2026-12-02,
  against the daemon: on an emulator (API 37, manual address `10.0.2.2:8000`) pairing, the shell,
  Settings and a revoked token sending back to pairing; on a Samsung Galaxy S8 (Android 8.0)
  pairing by address, discovery and reopening with the stored token (Android Keystore). **Not
  verified**: other phones or networks, the release build, the latency benchmark since this
  structure.
- Discovery needs the PC to let **mDNS in (UDP 5353)**. On Windows, a Wi-Fi network classed as
  *Public* blocks it: the daemon advertises its address but the phone stays on "Searching…", while
  the address typed by hand still works (TCP 8000 goes through). Fix, as an administrator, with the
  path of the Python that runs the daemon (`Get-Process python` shows it; the `.venv` one starts the
  base interpreter):
  `netsh advfirewall firewall add rule name="DVL mDNS in" dir=in action=allow program="<python.exe>" protocol=UDP localport=5353 remoteip=localsubnet profile=public,private`,
  or class the network as *Private*. Check the demo PC before the defence.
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
- The Remote tab shows what plays (the now playing card) but has no playback command yet (#161); the
  Library, Queue and Send tabs are empty states (#163, #164).
- shortcut: the [player state](player-link.md) reconnects to the same address only: a daemon whose
  address changed during an outage is not found until the app is reopened; to upgrade when that
  happens in use, by looking for the daemon id again while reconnecting.
- shortcut: the [now playing card](now-playing.md) keeps the position of the last event, it does not
  count between two (about one per second); to upgrade if the bar looks jerky on a real phone.
- Checked on 2026-12-14 on an emulator (API 37, manual address `10.0.2.2:8000`) against the Windows
  desktop app: the now playing card followed a film started, paused, moved and stopped, with its
  poster; after Wi-Fi and data off then on, the right state came back in about 5 s; TalkBack said a
  new title and the connection changes, not the position; nothing was cut at 200 % text. **Not
  checked yet** on a real phone.
- The reconnection of the player state is **not checked yet** on a real phone by turning the Wi-Fi
  off and on (checked on an emulator, see above).
