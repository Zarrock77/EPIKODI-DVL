# Discovery, pairing and manual address

Part of the [mobile app documentation](README.md). What the daemon announces, and when it
disappears from the list: [discovery.md](../daemon/discovery.md).

## How it works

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
one on the desktop app), the user types the 6-digit code, the token is stored under `host:port` in
the `TokenStore`. A phone paired once by hand and then discovered at the same `host:port` finds its
token again.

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

`DaemonDiscovery` and `DaemonConnector` (which holds the `TokenStore`) are injected in `RemoteApp`,
so tests use fakes and need neither a network, a daemon nor the Android keystore. The token is never
logged, shown or put in a URL. The calls go through the generated `packages/api_client` (see
[generated client](../daemon/api-client.md)); how the session is built is in the
[README](README.md#the-session).
