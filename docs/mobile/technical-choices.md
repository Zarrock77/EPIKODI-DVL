# Technical choices and Android configuration

Part of the [mobile app documentation](README.md).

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
