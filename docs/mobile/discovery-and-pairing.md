# Discovery, pairing and manual address

Part of the [mobile app documentation](README.md). What the daemon announces, and when it
disappears from the list: [discovery.md](../daemon/discovery.md).

## How it works

0. At launch, `LaunchScreen` first tries to reconnect to the media center paired last (see
   [Reconnecting at launch](#reconnecting-at-launch)); the steps below are what follows when there
   is none, or when it was not found.
1. `DiscoveryScreen` subscribes to `DaemonDiscovery.daemons()`, a stream that emits the full list
   of daemons each time it changes. While it is empty it shows "Searching…". Each daemon is a row.
2. Tapping a row opens `PairingScreen`. It asks `DaemonConnector.stored` for a session built on the
   stored token of that daemon (`TokenStore`).
   - **No token**: pairing form. The user types the 6-digit code shown on the desktop app and a
     device name (default "My phone"). `DaemonConnector.pair` sends `POST /pair {"code",
     "device_name"}` and, on success, stores the token.
   - **Token** (stored or just received): `GET /sources` with `Authorization: Bearer <token>`
     checks it, then the remote ([`RemoteShell`](README.md#the-remote-shell)) replaces the screen.
3. Errors, all shown as text in a live region, worded by `AppError.message`
   ([error mapping](README.md#errors)):
   - The form shows the daemon address (`host:port`) in large text with a hint to compare it with
     the address on the TV before typing the code, since a fake service on the Wi-Fi could steal it.
   - `POST /pair` answers 429 (`too_many_attempts`): "Too many wrong codes: pairing is blocked for
     about N minutes", N coming from `Retry-After` (seconds, rounded up), or "for a few minutes"
     when the header is absent or not a number.
   - `POST /pair` answers 401 or 403: "Code refused: wrong, expired (a code lasts 2 minutes) or
     already used". The user fixes the code or asks for a new one on the TV.
   - `GET /sources` answers 401 (token revoked with `DELETE /devices/{id}`, or daemon started
     with another database): the token is deleted and the form comes back with an explanation.
     The same happens on any later screen: the shell sends the user back here.
   - No answer (network failure, timeout of 5 s): "The media center does not answer", with a
     Retry button; the token is kept. Another status or an unexpected body gets its own message.
4. If the discovery itself fails (for example Wi-Fi off), a message and a Retry button appear.
5. The **"Enter the address by hand"** button sits under the list in every state (searching, list,
   discovery failed). It opens a dialog; the typed address goes through `parseAddress` and, if valid,
   opens the same `PairingScreen` as a tapped row. See the next section.

## Pairing by scanning the QR code

The "Pair a phone" window of the desktop app shows a QR code of `mediad://pair?v=1&host=...&port=...&code=...`
(format in ADR 0004). The phone reads it instead of making the user find the daemon and type the code.

1. **Entry points**: a "Scan the QR code" button on the discovery screen (above "Enter the address by
   hand") and under the pairing form. Both open `QrScanScreen` (`lib/screens/qr_scan_screen.dart`): a short
   explanation, the camera preview, and a "Type the code instead" button that goes back.
2. **Camera permission**: asked by the scanner plugin when the preview starts, so only after the tap.
   If it is refused, or the camera cannot start, the preview is replaced by a message that points
   to the typed code and to the phone settings.
3. **Parsing** (`parsePairingUri`, `lib/connection/pairing_uri.dart`): the scheme must be `mediad` and the host `pair`; `v` must be `1`;
   `host` and `port` go through `parseAddress`, the same strict check as a typed address; `code`
   must be 6 digits. Another `v` shows "newer version of DVL ... type the code"; any other text
   shows "Not a pairing QR code", both as an `AlertBox`. The scan screen stays open in both cases.
4. **Pairing**: a valid code opens the `PairingScreen` of the scanned address with the code filled in
   and the text "QR code read: the code is filled in. Check the address, then pair." The user taps
   Pair: the scan does not pair by itself, because ADR 0004 accepts the risk of a QR code printed
   by someone else only because the phone shows the address before pairing. Then the flow is the
   one of a typed code: `POST /pair` with the wrong-code limits, the token stored, the remote opened.
   Scanning from the pairing form of another daemon replaces that screen with the scanned one.

The typed code stays a complete path for every screen reader user and every phone without a camera.
Opening the app from the system camera (a deep link on `mediad://`) is out of scope.

## Reconnecting at launch

`TokenStore` (`lib/connection/token_store.dart`) keeps, in the Android Keystore, the token of each daemon and the
**last daemon** written: its id, name and address. A daemon is keyed by its **id**, so the phone
recognises it when its IP changes. The id comes from the `id` of the mDNS TXT record
(`endpointOf` in `lib/connection/discovery.dart`), or, for a typed or scanned address, from the
`daemon_id` of `GET /health` (`DaemonConnector.daemonId`), asked right after pairing. Only a daemon
too old to give an id is keyed by `host:port`. Writing a token makes that daemon the last one.

**The id proves nothing.** It is public (mDNS, open `GET /health`), so any device on the Wi-Fi can
claim it. A token kept by id is therefore only sent to the **address it was issued for**, kept next
to it (`device_address@<id>`), or to one the user confirmed. When the id is found at another address
(the daemon moved, or a device pretends to be it), `PairingScreen` shows that address in large text
with "This phone is paired with <name> at <old address>. Check that the address above is the one
shown on the TV…" and two buttons: **Use this address** (the token may go there from now on, the
address and the last daemon are updated) or **Pair again** (the form). Nothing is sent before that
choice. A typed or scanned address carries no id: it only finds a token kept under its own
`host:port`, and `stored()` calls nothing.

A token kept by `host:port` (a daemon paired before ids, or too old to give one) is only read for an
endpoint without an id: another daemon that later gets that IP does not receive it. It moves to the
id when the id is learnt at that same address: right after pairing, or at launch when the last
daemon, stored without an id, answers `GET /health` with one. Deleting a token forgets the last
daemon when it has the same address or the same id. What the daemon announces:
[discovery](../daemon/discovery.md).

`LaunchScreen` (`lib/screens/launch_screen.dart`) is the first screen. With no last daemon it shows the discovery
list at once. Otherwise it shows "Connecting to <name>…" while `findLastDaemon` (`lib/connection/reconnect.dart`) runs, for 6 seconds at
most:

1. `GET /health` on the last address (`DaemonConnector.daemonId`). It is taken when it answers with the same id,
   or when one side has no id (an older daemon, or a last daemon stored before ids, which then
   learns the id).
2. At the same time, when the last daemon has an id, mDNS is browsed for that id: a daemon found at
   another address is opened there, and the pairing screen asks the user to check that address on
   the TV before the token goes there (see above).
3. Found: its `PairingScreen` opens on top of the discovery list. Its usual flow checks the token
   with `GET /sources`: the remote opens, or, on `401` (the phone was revoked on the TV), the token is
   deleted and the pairing form says "This phone is no longer paired".
4. Not found in time, or another daemon answers at the last address: the discovery list, with
   "<name> not found. Check that the media center is on and on the same Wi-Fi..." and a
   "Reconnect to <name>" button. Never an endless spinner. The message goes away once the user
   opens another media center from the list.

**Forget**: "Forget this media center", in Settings (from the remote's status line), deletes the token and the last
daemon on the phone and goes back to the list. The TV still lists the phone until it is revoked there.

## Connecting without discovery (manual address)

mDNS is multicast, and multicast does not always get through: Android emulators sit behind a
virtual NAT, and many boxes, school or company Wi-Fi networks block it between devices (client
isolation). Without a fallback, the app would be unusable there. So the discovery is a convenience,
never a requirement: the user can type the address instead.

**What the user types**: `host` or `host:port`, for example `192.168.1.10:8000`, `10.0.2.2:8000` or
`salon.local`. The port defaults to `8000` (`defaultPort`, the daemon's `MEDIAD_PORT` default).

**What `parseAddress` accepts and refuses** (`lib/discovery.dart`, covered by a unit test):

| Input | Result |
|---|---|
| `192.168.1.10:8000`, `salon.local:9000` | accepted |
| ` 10.0.2.2 ` (spaces, no port) | accepted, port 8000 |
| empty, `:8000` | refused (no host) |
| `host:0`, `host:70000`, `host:abc` | refused (port outside 1 to 65535, or not a number) |
| `http://host:8000` | refused (no scheme: the app always speaks plain HTTP for now) |
| `host/path`, `host?x=1`, `user@host` | refused (no path, query or credentials) |

This is the trust boundary of the field, hence the strict parsing: the value ends up in the URL
that receives the pairing code, and nothing else than a host and a port can be put there.

**What happens next**: the entry becomes a `DaemonEndpoint` named after its host, then the flow is
exactly the one of a discovered daemon: the form shows the address in large text (compare it with the
one on the desktop app), the user types the 6-digit code, the token is stored in the `TokenStore`
under the daemon id learnt from `GET /health` (by `host:port` only for a daemon too old to give one),
with this address as the one the token may go to. The same daemon discovered later by mDNS at that
address finds its token; at another address, the user is asked to check it first.

**Accessibility**: the dialog field has a visible label ("Address") and a helper text with an
example; an invalid entry shows its error under the field; the three buttons (open, Cancel,
Connect) are at least 48 dp, checked by a widget test.

**Security note**: typing an address does not weaken the pairing: the code is still required, still
single use and limited to 2 minutes, and the per-IP lockout of ADR 0004 still applies. A wrong
address only leads to an unreachable message, never to a pairing with someone else, since the code is
read on the desktop app of the daemon the user means to reach.

`NsdDaemonDiscovery` browses `_mediad._tcp`, the type registered by the daemon in
`daemon/mediad/api/mdns.py`, and asks the plugin for IPv4 addresses. A service is listed only once the
OS has resolved its address and port.

`DaemonDiscovery`, `DaemonConnector` (which holds the `TokenStore`) and the QR scanner are injected in `RemoteApp`,
so tests use fakes and need neither a network, a daemon nor the Android keystore. The token is never
logged, shown or put in a URL. The calls go through the generated `packages/api_client` (see
[generated client](../daemon/api-client.md)); how the session is built is in the
[README](README.md#the-session).
