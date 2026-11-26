# ADR 0004: Pairing and authentication

- **Status**: accepted, subject to the S0 prototype
- **Date**: 2026-10-21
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
     `{"code": "123456", "expires_in": 120}`: 6 digits, valid 120 seconds, single use, one active code
     at a time. The desktop app shows it on screen.
   - The phone sends `POST /pair` with `{"code": "123456", "device_name": "..."}`. This route is open.
     On success the daemon answers `{"device_id": "...", "token": "..."}`; the code is burnt.
   - Wrong codes are limited per client address: 5 wrong codes from one IP block that IP for 5 minutes
     (`429` with `Retry-After`, even for the right code). A global cap of 30 wrong codes, from any
     address, cancels the active code and a new one must be requested.
   - The daemon keeps only a SHA-256 hash of each device token, never the token itself. Devices are kept
     in SQLite (since #26) and survive a restart.
   - `GET /devices` lists paired devices and `DELETE /devices/{device_id}` revokes one (local token only).

Permissions:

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
| Pairing by QR code only | Good for later (same code in a QR), but a phone needs a camera permission and a scanner dependency; the 6-digit code covers the S0 prototype |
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

## To validate in the S0 prototype

- A phone pairs with a code shown by the desktop app, then reads `/health` and the library.
- A request without a token, or with a revoked one, is refused.
- The desktop app starts the daemon, authenticates and plays without any manual step.
