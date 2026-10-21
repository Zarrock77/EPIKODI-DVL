# Mobile app (`apps/mobile`)

## Purpose

The mobile app is the remote control of the media center (see
`docs/adr/0002-daemon-clients-architecture.md`). It plays nothing and keeps no data of its own.
This first screen only proves S0 criterion 4: the phone **discovers the daemon over mDNS**, lists
the daemons found, and checks one of them with `GET /health`. Pairing and playback commands come
later.

Native Flutter, Android target only (see the scope choices in `CLAUDE.md`). Package id
`dev.salon.salon_mobile`, a neutral placeholder until the group picks the product name.

## Files

| File | Role |
|---|---|
| `lib/main.dart` | Entry point and `RemoteApp` (theme), takes the discovery and the health client |
| `lib/discovery.dart` | `DaemonEndpoint`, `DaemonDiscovery` interface, `NsdDaemonDiscovery` |
| `lib/health_client.dart` | `HealthClient` interface, `HttpHealthClient`, `HealthException` |
| `lib/home_page.dart` | The only screen: list of daemons and result of the health check |
| `test/home_page_test.dart` | Widget tests with fakes (offline), semantics, 48 dp, contrast |
| `test/health_client_test.dart` | Unit tests of `HttpHealthClient` with `MockClient` |

## How it works

1. `HomePage` subscribes to `DaemonDiscovery.daemons()`, a stream that emits the full list of
   daemons each time it changes. Cancelling the subscription stops the discovery.
2. While the list is empty it shows "Searching…". Each daemon is a row (name, `host:port`).
3. Tapping a row calls `HealthClient.health(daemon)`, which does `GET http://host:port/health`
   (5 s timeout) and shows `<name>: status ok`, or the reason of the failure.
4. If the discovery itself fails (for example Wi-Fi off), a message and a Retry button appear.

`NsdDaemonDiscovery` browses `_epikodi._tcp`, the type registered by the daemon in
`daemon/mediad/mdns.py`, and asks the plugin for IPv4 addresses. A service is listed only once the
OS has resolved its address and port.

Both `DaemonDiscovery` and `HealthClient` are injected in `RemoteApp`, so tests use fakes and need
neither a network nor a daemon.

## Choice of the mDNS package: `nsd`

| Candidate | Verdict |
|---|---|
| **`nsd`** (5.0.1) | Chosen. Uses the Android system `NsdManager`, which holds the multicast handling itself; also covers iOS, macOS and Windows if the scope grows. Small API (`startDiscovery`, a `ChangeNotifier` of services). |
| `multicast_dns` | Pure Dart (flutter.dev), but it opens its own multicast sockets: on Android it needs a multicast lock and native code that the app would have to add and maintain. |

The check that `nsd` finds the real daemon on a real phone **has not been done** (see Known
limits).

## Android configuration

`android/app/src/main/AndroidManifest.xml` declares:

- `INTERNET` and `CHANGE_WIFI_MULTICAST_STATE`, required by `nsd`;
- `usesCleartextTraffic="true"`: the daemon speaks plain HTTP on the local network (ADR 0002 has no
  TLS yet), and Android blocks cleartext by default.

## Accessibility

- Each daemon row is a `Semantics` button with the label "Check <name>, <host> port <port>" and a
  tap action; the visible texts are excluded to avoid a double announcement.
- The result line is a live region, so a screen reader announces it when it changes.
- Touch targets are at least 48 dp (`ListTile.minTileHeight`, minimum size of the Retry button),
  checked by widget tests.
- Colors come from the Material 3 scheme; a test checks that text/background pairs reach 4.5:1.
  The result is text, never a color alone.
- Not done yet: a test with large system text, and a TalkBack pass on a device.

## Run and test

From `apps/mobile`:

```
flutter pub get
flutter analyze
flutter test
flutter run            # needs an Android device or emulator on the same network as the daemon
```

To have something to discover, start the daemon bound to a LAN address
(`MEDIAD_HOST=<lan ip>`, see `docs/daemon.md`); the default `127.0.0.1` is not reachable from a phone.

## Known limits

- shortcut: the health call is a hand-written HTTP request, to be replaced by the generated
  `packages/api_client` once it exists.
- The `apk` build and the run on a device were **not** verified: no Android SDK on the development
  machine at the time of writing (`flutter build apk --debug` stops at "No Android SDK found").
  Discovery against a real daemon is therefore untested.
- Android emulators sit behind a virtual network that does not forward multicast: discovery needs a
  real phone on the same Wi-Fi as the daemon.
- The daemon advertises its bind address as is (see the `shortcut:` in `daemon/mediad/mdns.py`), so
  it is discoverable from the phone only when bound to a LAN address.
- Only one screen; no pairing, no token, no persistence of the chosen daemon.
