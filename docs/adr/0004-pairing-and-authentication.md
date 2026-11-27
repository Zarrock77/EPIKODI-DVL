# ADR 0004: Pairing and authentication

- **Status**: accepted (S0 checks passed, see [S0 results](#s0-results))
- **Date**: 2026-10-21, QR code added on 2026-11-18 (#256)
- **Decision makers**: the group (names to be filled in)
- **Depends on**: ADR 0002 (daemon + clients architecture, rule 4)

## Context

ADR 0002 requires every call to be authenticated, except `GET /health` and the pairing route. Today
the daemon has no authentication, so it must stay on the loopback interface: anyone who can reach its
port can register sources (with passwords), make it fetch any URL, and control the player. The mobile
app cannot work until the daemon listens on the local network, so authentication comes first.

Constraints: no account and no internet (offline mode), a living-room use (a TV and a phone, no
keyboard), a school-project budget, and the legal rule of no secret on disk in clear.

## Decision

Two kinds of credentials, both sent as `Authorization: Bearer <token>` (HTTP and WebSocket handshake).

1. **Local token**, for the desktop app.
   - The desktop app generates 32 random bytes (hex) each time it starts the daemon and passes them in
     the environment variable `MEDIAD_LOCAL_TOKEN`. It is never written to disk.
   - A daemon started by hand without that variable generates a token and prints it once on its
     standard output, for development.
   - A daemon that already runs (reused by the desktop app) keeps its own token: the desktop app then
     reads `MEDIAD_LOCAL_TOKEN` from its own environment, else reports that it cannot authenticate.
2. **Device token**, for each paired phone.
   - The desktop app asks for a pairing code with `POST /pairing` (local token). The daemon answers
     `{"code": "123456", "expires_in": 120, "pairing_uri": "..."}`: 6 digits, valid 120 seconds, single
     use, one active code at a time. The desktop app shows the code and a QR code of `pairing_uri`
     (see [QR code](#qr-code)).
   - The phone sends `POST /pair` with `{"code": "123456", "device_name": "..."}`. This route is open.
     On success the daemon answers `{"device_id": "...", "token": "..."}`; the code is burnt.
   - Wrong codes are limited per client address: 5 wrong codes from one IP block that IP for 5 minutes
     (`429` with `Retry-After`, even for the right code). A global cap of 30 wrong codes, from any
     address, cancels the active code and a new one must be requested.
   - The daemon keeps only a SHA-256 hash of each device token, never the token itself. Devices are kept
     in SQLite (since #26) and survive a restart.
   - `GET /devices` lists paired devices and `DELETE /devices/{device_id}` revokes one (local token only).

### QR code

The QR code carries a URI that holds everything a phone needs to pair, so the user types nothing:

```
mediad://pair?v=1&host=192.168.1.20&port=8000&code=123456
```

- `v`: version of this format (`1`). A phone refuses a version it does not know and falls back to the code.
- `host` and `port`: the address the daemon advertises on the network (`advertised_address` in
  `daemon/mediad/api/mdns.py`, the same one as mDNS), never the `127.0.0.1` the desktop app uses.
- `code`: the same one-time code as the 6 digits shown below the QR code.

The **daemon builds the URI**, because it is the only part that knows its advertised address. When that
address is a loopback one (the default `MEDIAD_HOST=127.0.0.1`, or a daemon bound to every interface on a
machine with no network), no phone can reach it: `pairing_uri` is `null` and the desktop app explains how to
make the daemon reachable instead of showing a QR code. It is `null` too when mDNS is off (`MEDIAD_MDNS=off`,
as in the Docker image), because a container's own address is not the one phones reach.

A URI rather than a JSON object: shorter, so the QR code has fewer modules and reads from farther away, and
Dart parses it with `Uri.parse`. The `mediad` scheme would also let Android open the app from the system
camera (not in scope, see #160).

The 6-digit code stays the fallback: a phone with no camera, a camera permission refused, or a screen reader
user who cannot aim at the screen types the code (with the address found by mDNS or typed by hand).

Security rules of the QR code:
- It holds nothing durable: no device token, no local token. It is worth exactly the 6-digit code.
- Same lifetime and single use as the code (120 s, burnt by the first successful `POST /pair`); "New code"
  renews both, and an expired code hides the QR code.
- The phone still sends `POST /pair` with the code, so the wrong-code limits apply unchanged.
- The URI is not logged, like the code.
- Accepted risk: a QR code printed by someone else could send a phone to another daemon. The phone shows
  the address before pairing, and the attacker would need to be in the living room.

### Permissions


| Route | Open | Device token | Local token |
|---|---|---|---|
| `GET /health`, `POST /pair` | yes | yes | yes |
| `GET /sources`, `POST /sources/{id}/scan`, `GET /player`, `POST /player/play` | no | yes | yes |
| `GET /profiles`, `GET /profiles/active`, `GET /avatars`, `GET /avatars/{name}` (#299, #300) | no | yes | yes |
| `POST /sources`, `POST /pairing`, `GET /devices`, `DELETE /devices/{id}`, `WS /ws/player` | no | no | yes |
| `POST /profiles`, `PATCH /profiles/{id}`, `DELETE /profiles/{id}`, `POST /profiles/{id}/activate` (#299, #300) | no | no | yes |

A phone can browse and drive playback; it cannot add sources (which carry passwords), pair other
devices or register as the player. It can read the profiles but not create, change or delete them.

Rules for the implementation:
- Compare tokens in constant time (`secrets.compare_digest`).
- Never put a token in a URL, a log line or an error message.
- A missing or wrong token answers `401`; a valid token without the right permission answers `403`.
- Binding to a non-loopback address becomes allowed (`MEDIAD_HOST`); loopback stays the default.

## Alternatives considered

| Option | Why not |
|---|---|
| Shared password typed on the phone | No keyboard-friendly flow on a TV, and one leaked password gives access forever |
| Pairing by QR code only | Needs a camera, a camera permission and aiming at the screen, which excludes some users; the QR code is offered next to the 6-digit code, not instead of it |
| QR code holding a JSON object | Longer than a URI for the same content, so a denser QR code, harder to read from a sofa |
| QR code built by the desktop app | The desktop app only knows `127.0.0.1`; only the daemon knows its advertised address |
| mTLS (client certificates) | Too heavy for the capacity of the group, certificate handling on Android |
| No authentication, loopback only | Blocks the mobile app, which is a requirement of the brief |

## Consequences

Positive:
- The daemon can listen on the local network without being open to everyone on it.
- Device tokens are revocable one by one, and the daemon never stores them in clear.
- Same rules for tests as the rest of the API: offline, no real network.

Negative:
- Traffic is plain HTTP on the local network, so a token can be read by someone sniffing the Wi-Fi.
  Accepted for the prototype; HTTPS with a self-signed certificate is a later issue.
- The desktop app and the mobile app both need a pairing screen.

## S0 results

The three checks of the S0 prototype passed (see the [POC report](../poc-report.md)):

- A phone pairs with a code shown by the desktop app, then reads `/health` and the library (real Android
  phone, [discovery-and-pairing.md](../mobile/discovery-and-pairing.md)).
- A request without a token, or with a revoked one, is refused (`daemon/tests/test_auth.py`).
- The desktop app starts the daemon, authenticates and plays without any manual step
  ([daemon-connection.md](../desktop/daemon-connection.md)).
