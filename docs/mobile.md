# Mobile app (`apps/mobile`)

## Purpose

The mobile app is the remote control of the media center (see
`docs/adr/0002-daemon-clients-architecture.md`). It plays nothing and keeps no data of its own,
only its device token. It **discovers the daemon over mDNS** (S0 criterion 4), **pairs** with it
(`docs/adr/0004-pairing-and-authentication.md`) and proves the pairing with an authenticated
`GET /sources`. Playback commands come later.

Native Flutter, Android target only (see the scope choices in `CLAUDE.md`). Package id
`dev.salon.salon_mobile`, a neutral placeholder until the group picks the product name.

## Files

| File | Role |
|---|---|
| `lib/main.dart` | Entry point and `RemoteApp` (theme), takes the discovery, the pairing client and the token store |
| `lib/discovery.dart` | `DaemonEndpoint`, `DaemonDiscovery` interface, `NsdDaemonDiscovery` |
| `lib/pairing_client.dart` | `PairingClient` interface, `HttpPairingClient` (`POST /pair`, `GET /sources`), `PairingException`, `Source` |
| `lib/token_store.dart` | `TokenStore` interface, `SecureTokenStore` (`flutter_secure_storage`) |
| `lib/home_page.dart` | List of daemons found; tapping one opens its page |
| `lib/daemon_page.dart` | Pairing form, then the sources of the daemon |
| `test/fakes.dart` | Fake discovery, token store and pairing client shared by the widget tests |
| `test/*_test.dart` | Offline tests: `MockClient` for the HTTP client, fakes for the screens |

## How it works

1. `HomePage` subscribes to `DaemonDiscovery.daemons()`, a stream that emits the full list of
   daemons each time it changes. While it is empty it shows "Searching…". Each daemon is a row.
2. Tapping a row opens `DaemonPage`. It reads the stored token of that daemon (`TokenStore`).
   - **No token**: pairing form. The user types the 6-digit code shown on the desktop app and a
     device name (default "My phone"). `POST /pair {"code", "device_name"}`; on success the token
     is stored, then the sources are loaded.
   - **Token**: `GET /sources` with `Authorization: Bearer <token>`; the sources (id's `url`) are
     listed. A Refresh button repeats the call.
3. Errors, all shown as text in a live region:
   - The form shows the daemon address (`host:port`) in large text with a hint to compare it with
    the address on the TV before typing the code, since a fake service on the Wi-Fi could steal it.
  - `POST /pair` answers 429 (`PairingFailure.blocked`): "Too many wrong codes: pairing is blocked
    for about N minutes", N coming from `Retry-After` (seconds, rounded up), or "for a few minutes"
    when the header is absent or not a number.
  - `POST /pair` answers 401 or 403: "Code refused: wrong, expired (a code lasts 2 minutes) or
     already used". The user fixes the code or asks for a new one on the TV.
   - `GET /sources` answers 401 (token revoked with `DELETE /devices/{id}`, or daemon restarted
     since devices are in memory): the token is deleted and the form comes back with an
     explanation.
   - Network failure, timeout (5 s), another status or an unexpected body: "unreachable or
     answered something unexpected". The token is kept.
4. If the discovery itself fails (for example Wi-Fi off), a message and a Retry button appear.

`NsdDaemonDiscovery` browses `_mediad._tcp`, the type registered by the daemon in
`daemon/mediad/mdns.py`, and asks the plugin for IPv4 addresses. A service is listed only once the
OS has resolved its address and port.

`DaemonDiscovery`, `PairingClient` and `TokenStore` are injected in `RemoteApp`, so tests use fakes
and need neither a network, a daemon nor the Android keystore. The token is never logged, shown or
put in a URL.

## Token storage: `flutter_secure_storage`

The device token is a secret (it gives control of the daemon), and `CLAUDE.md` forbids secrets on
disk in clear. `shared_preferences` writes plain XML, readable on a rooted phone or in a backup.
`flutter_secure_storage` (11.x) encrypts the value with a key held in the Android Keystore.
Writing that by hand would need native code, so the dependency is worth it. It is mocked in tests
through the `TokenStore` interface.

## Choice of the mDNS package: `nsd`

| Candidate | Verdict |
|---|---|
| **`nsd`** (5.0.1) | Chosen. Uses the Android system `NsdManager`, which holds the multicast handling itself; also covers iOS, macOS and Windows if the scope grows. Small API (`startDiscovery`, a `ChangeNotifier` of services). |
| `multicast_dns` | Pure Dart (flutter.dev), but it opens its own multicast sockets: on Android it needs a multicast lock and native code that the app would have to add and maintain. |

Checked on a real phone (Samsung Galaxy S8, Android, same Wi-Fi as the PC): `nsd` finds the daemon
and `GET /health` answers `ok`.

## Android configuration

`android/app/src/main/AndroidManifest.xml` declares:

- `INTERNET` and `CHANGE_WIFI_MULTICAST_STATE`, required by `nsd`;
- `usesCleartextTraffic="true"`: the daemon speaks plain HTTP on the local network (ADR 0002 has no
  TLS yet), and Android blocks cleartext by default.

## Accessibility

- Each daemon row is a `Semantics` button with the label "Open <name>, <host> port <port>" and a
  tap action; the visible texts are excluded to avoid a double announcement.
- The pairing fields have visible labels ("Pairing code", "Device name") that screen readers read;
  validation errors appear under the field.
- Error and status messages are live regions, so a screen reader announces them when they appear.
- Touch targets are at least 48 dp (`ListTile.minTileHeight`, minimum size of buttons, height of
  the fields), checked by widget tests.
- Colors come from the Material 3 scheme; tests check that text/background pairs, including the
  error text, reach 4.5:1. Errors are text, never a color alone.
- Not done yet: a test with large system text, and a TalkBack pass on a device.

## Run and test

From `apps/mobile`:

```
flutter pub get
flutter analyze
flutter test
flutter build apk --debug
flutter run            # needs an Android device or emulator on the same network as the daemon
```

To have something to discover, start the daemon bound to a LAN address
(`MEDIAD_HOST=<lan ip>`, see `docs/daemon.md`); the default `127.0.0.1` is not reachable from a phone.
Pairing needs a daemon and a desktop app that implement ADR 0004 (`POST /pairing` gives the code).

## Known limits

- shortcut: the `/pair` and `/sources` calls are hand-written HTTP requests, to be replaced by the
  generated `packages/api_client` once it exists.
- shortcut: the token is keyed by `host:port`, so a daemon whose IP changes must be paired again;
  to upgrade with a stable daemon id from the discovery.
- ADR 0004 gives no status for a wrong versus an expired code, so both are one message. The app
  treats 401 and 403 on `/pair` as "code refused".
- Verified: offline tests, `flutter analyze` and `flutter build apk --debug` succeed. The earlier
  discovery check ran on a Samsung Galaxy S8. **Not verified**: pairing against the real daemon and
  on a phone, the Android Keystore storage on a device, other phones or networks, the release build.
- Android emulators sit behind a virtual network that does not forward multicast: discovery needs a
  real phone on the same Wi-Fi as the daemon.
- The daemon advertises its bind address as is (see the `shortcut:` in `daemon/mediad/mdns.py`), so
  it is discoverable from the phone only when bound to a LAN address.
- The sources are only listed: no playback command yet, and no persistence of the chosen daemon.
