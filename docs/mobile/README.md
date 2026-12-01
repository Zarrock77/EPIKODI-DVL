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
| `lib/main.dart` | Entry point and `RemoteApp` (theme), takes the discovery, the pairing client, the token store, the probe and the scanner |
| `lib/discovery.dart` | `DaemonEndpoint`, `DaemonDiscovery` interface, `NsdDaemonDiscovery`, `parseAddress` (manual entry), `defaultPort` |
| `lib/pairing_client.dart` | `PairingClient` interface, `HttpPairingClient` (built on the generated `packages/api_client`), `PairingException` |
| `lib/token_store.dart` | `TokenStore` interface, `SecureTokenStore` (`flutter_secure_storage`): tokens by daemon id or `host:port`, and the last daemon |
| `lib/reconnect.dart` | `LaunchPage` (first screen), `findLastDaemon`, `DaemonProbe` and `HttpDaemonProbe` (`GET /health`) |
| `lib/home_page.dart` | List of daemons found, "Scan the QR code" and "Enter the address by hand" buttons; each opens the daemon page |
| `lib/qr_scan.dart` | `parsePairingUri` (ADR 0004 URI), `QrScanPage`, `cameraScanner` (`mobile_scanner`) |
| `lib/daemon_page.dart` | Pairing form, then the sources of the daemon and the entry to the benchmark |
| `lib/latency_page.dart`, `lib/latency_stats.dart` | Latency benchmark screen, and its statistics (pure Dart) |
| `test/fakes.dart` | Fake discovery, token store, pairing client, probe and scanner shared by the widget tests |
| `test/*_test.dart` | Offline tests: `MockClient` for the HTTP client, fakes for the screens |

## Pages

| Page | What is in it |
|---|---|
| [discovery-and-pairing.md](discovery-and-pairing.md) | How the app finds and pairs with the daemon (list, QR code, manual address) and reconnects to it at launch |
| [technical-choices.md](technical-choices.md) | Token storage, the QR code scanner, the mDNS package, the Android configuration |
| [latency-benchmark.md](latency-benchmark.md) | The phone -> player latency benchmark against the 200 ms target, and its limits |
| [accessibility.md](accessibility.md) | What is implemented and tested, what is not |
| [run-and-test.md](run-and-test.md) | Commands, and the three ways to try the app (phone, emulator, network without multicast) |
| [known-limits.md](known-limits.md) | Shortcuts, and what is verified or not |
