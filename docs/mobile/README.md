# Mobile app (`apps/mobile`)

## Purpose

The mobile app is the remote control of the media center (see
`docs/adr/0002-daemon-clients-architecture.md`). It plays nothing and keeps no data of its own,
only its device token. It **discovers the daemon over mDNS** (S0 criterion 4), **pairs** with it
(`docs/adr/0004-pairing-and-authentication.md`), then opens the **remote**: a status line, the
[controls](remote.md) and three more tabs that the next user stories fill.

Native Flutter, Android target only (see the scope choices in `CLAUDE.md`). The Android label is
**DVL**; the package id stays `dev.salon.salon_mobile` (and the Dart package `salon_mobile`), a
neutral placeholder that nobody sees.

## Structure

`lib/` is split by role. A folder only depends on the ones above it in this table.

| Folder | Role | Files |
|---|---|---|
| `lib/connection/` | Everything that talks to the daemon, no widget | `discovery.dart` (`DaemonEndpoint`, `DaemonDiscovery`, `NsdDaemonDiscovery`, `parseAddress`), `token_store.dart` (`TokenStore`, `SecureTokenStore`), `daemon_session.dart` (`DaemonSession`, `DaemonConnector`, `daemonDio`), `remote_commands.dart` (`RemoteCommands`, the queue of the [remote](remote.md)), `app_error.dart` (`AppError`, `AppErrorKind`), `track_names.dart` (`trackName`), `pairing_uri.dart` (`parsePairingUri`, the QR code URI of ADR 0004), `reconnect.dart` (`findLastDaemon`), `player_link.dart` (`PlayerLink`, `PlayerState`, `LinkState`, [player state](player-link.md)) |
| `lib/screens/` | One file per screen | `launch_screen.dart` (first screen: reconnects to the last daemon), `discovery_screen.dart` (daemons found, QR code scan, address typed by hand), `qr_scan_screen.dart` (camera preview, `cameraScanner` on `mobile_scanner`), `pairing_screen.dart` (stored token or pairing form), `remote_shell.dart` (status line and tabs), `remote_controls.dart` (the [remote](remote.md) tab), `track_sheet.dart` (subtitles and audio), `settings_screen.dart` (the media center, Forget, its sources) |
| `lib/theme/` | The DVL theme: colour roles, text styles, sizes ([theme](theme.md)) | `dvl_theme.dart` (`DvlTheme`, `DvlColors`, `veillee`, `DvlTextStyles`, `DvlSizes`, `dvlTheme()`) |
| `lib/widgets/` | Widgets shared by the screens | `dvl_button.dart` (`DvlButton.primary`, `.secondary`), `alert_box.dart` (`AlertBox`), `link_chip.dart` (`LinkChip`, "Connected" or "Reconnecting..."), `now_playing_card.dart` (`NowPlayingCard`, [what is playing](now-playing.md)) |
| `lib/haptics.dart` | The vibration of the remote and its setting ([accessibility](accessibility.md)) | `Haptics`, `haptics` |
| `lib/dev/` | Developer tools, hidden in a normal build | `latency_screen.dart`, `latency_stats.dart` ([latency benchmark](latency-benchmark.md)) |
| `lib/main.dart` | Entry point: `RemoteApp` gets the discovery, the connector and the QR scanner | |
| `assets/fonts/` | The fonts and their OFL licences ([theme](theme.md#fonts)) | |
| `test/` | Offline tests | `fakes.dart` (fake discovery, token store, scanner, event socket `FakeSocket`, `FakeDaemon`, a Dio adapter that answers the daemon routes, and `themed`), one `*_test.dart` per file of `lib/` that has logic or a screen, `accessibility_test.dart` (guidelines and text size on every screen) |

### The session

`DaemonConnector` opens the sessions: `pair` (`POST /pair`, then stores the token) or `stored`
(the token already stored for that endpoint, no call); `daemonId` calls the open `GET /health`
for the [reconnection at launch](discovery-and-pairing.md#reconnecting-at-launch). A `DaemonSession` holds the endpoint and one
generated `RestClient` on a `Dio` built by `daemonDio`: base URL `http://host:port`, 5 s timeouts and
the `Authorization: Bearer` header. Every screen after pairing calls the daemon through
`session.call((rest) => rest.<group>.<route>())`, never with its own `Dio`. The connector also takes
an optional `HttpClientAdapter` and `OpenSocket`: the app passes neither, tests pass a `FakeDaemon`
and `openFake`, so every screen runs offline. The session also holds `player`, the live state of the
TV ([player state](player-link.md)).

### Errors

`session.call` turns any failure into an `AppError` (`AppError.from`). It reads the `code` of the
ADR 0003 error body, or falls back on the status when the body has none:

| Answer | `AppErrorKind` | What the app does |
|---|---|---|
| `unauthorized` (401) | `unauthorized` | the session sets `unpaired`; the shell drops the token and goes back to pairing |
| 401 or 403 on `POST /pair` | `codeRefused` | "Code refused" under the form |
| `too_many_attempts` (429) | `tooManyAttempts` | "blocked for about N minutes", from `Retry-After` |
| `player_not_connected` (409) | `playerNotConnected` | "No player is connected: open DVL on the TV" |
| `nothing_playing` (409) | `nothingPlaying` | "Nothing is playing on the TV" |
| `volume_unknown` (409) | `volumeUnknown` | "The TV has not told its volume yet" |
| `source_unreachable` (502) | `sourceUnreachable` | "A source of the media center does not answer" |
| no answer (network, timeout), or the connection lost during a call | `unreachable` | "The media center does not answer", with Retry |
| anything else, or a body outside the schema | `unexpected` | "answered something unexpected" |

`AppError.message` gives the sentence for the user: what happened and what to do (ui-spec 12).

### State

No state management package. Each screen is a `StatefulWidget` that keeps what it shows and calls
`setState`. What screens share is the session, passed to each of them, and its two
`ValueNotifier`s: `unpaired`, which the shell listens to, and `player`
([player state](player-link.md)), read with a `ValueListenableBuilder`. The choice was looked at
again with the live data of #162: one value, written in one place and read where it is shown, is
what `ValueNotifier` already does, so a package would still add a dependency and a concept for
nothing.

### The remote shell

`RemoteShell` follows ui-spec section 9: the status line (media center name, connection chip,
Settings button) and the tab bar Remote, Library, Queue, Send. The Remote tab holds the
[now playing card](now-playing.md) above the [controls](remote.md); each other tab shows an empty
state that names the user story that will fill it (#163, #163, #164). Settings lists the sources of
the media center, the proof that the session works, and the developer tools when enabled. The shell
starts `session.player` when it opens and stops it when it closes.

### Adding a screen

1. Create `lib/screens/<name>_screen.dart`, a `StatefulWidget` that takes the `DaemonSession` (and
   nothing else it can get from it). A tab of the shell replaces its empty state in
   `remote_shell.dart`.
2. Call the daemon only through `session.call((rest) => ...)` and catch `AppError`: show
   `AlertBox(title: error.title, message: error.message)`. Do not handle `unauthorized`: the
   shell already sends the user back to pairing. A route missing from `RestClient` means the
   daemon's OpenAPI schema changed: regenerate `packages/api_client`, never write the call by hand.
3. Build it from the theme: colours from `DvlTheme.of(context).color`, text styles from `.text`,
   sizes from `DvlSizes`, actions with `DvlButton`, never a hex code or a size of your own
   ([theme](theme.md)). Give every interactive widget a label and a 48 dp target.
4. Test it offline: `test/<name>_screen_test.dart` pumps it in `themed(...)` with a session on a
   `FakeDaemon` that answers the routes it calls; add it to the map of
   `test/accessibility_test.dart`, which checks the guidelines and the 200 % text size.
5. Document it here (the structure table) or on its own page listed below and in `mkdocs.yml`.

## Pages

| Page | What is in it |
|---|---|
| [discovery-and-pairing.md](discovery-and-pairing.md) | How the app finds and pairs with the daemon (list, QR code, manual address) and reconnects to it at launch |
| [remote.md](remote.md) | The pad and the playback buttons: what each one calls, how the presses are sent |
| [now-playing.md](now-playing.md) | The card of the Remote tab: what it shows in each state, artwork, TalkBack |
| [player-link.md](player-link.md) | The live state of the TV over `/ws/events`: what it holds, reconnection, background, tests |
| [technical-choices.md](technical-choices.md) | Token storage, the QR code scanner, the mDNS package, the Android configuration |
| [latency-benchmark.md](latency-benchmark.md) | The phone -> player latency benchmark against the 200 ms target, and its limits |
| [theme.md](theme.md) | The DVL theme: colours, fonts and their licences, text styles, shared buttons and alert |
| [accessibility.md](accessibility.md) | What is implemented and tested, what is not |
| [run-and-test.md](run-and-test.md) | Run on an emulator (manual address `10.0.2.2:8000`, no mDNS) or a real phone, the tests and the CI job |
| [known-limits.md](known-limits.md) | Shortcuts, and what is verified or not |
