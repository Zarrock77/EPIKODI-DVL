# Daemon: authentication

Part of the [daemon documentation](README.md). The why, and the alternatives, are in
[ADR 0004](../adr/0004-pairing-and-authentication.md).

## Two kinds of token

Every route except `GET /health` and `POST /pair` needs `Authorization: Bearer <token>`, on HTTP
and on the WebSocket handshake.

- **Local token**, for the desktop app. Read from `MEDIAD_LOCAL_TOKEN`
  ([configuration](configuration.md)). If unset, the daemon generates one and prints
  `MEDIAD_LOCAL_TOKEN=<hex>` once on its standard output (development); it is never logged again.
  It lives as long as the daemon process.
- **Device token**, one per paired phone. Random, returned once by `POST /pair`, valid until it is
  revoked (no expiry).

## Permissions

| Route | Device token | Local token |
|---|---|---|
| `GET /sources`, `POST /sources/{id}/scan`, `POST` and `GET /sources/{id}/index`, `GET /sources/{id}/stream`, `GET /player`, `POST /player/play`, `/pause`, `/resume` | yes | yes |
| `POST /sources`, `DELETE /sources/{id}`, `GET /folders`, `POST /pairing`, `GET /devices`, `DELETE /devices/{id}`, `WS /ws/player` | no | yes |

`GET /openapi.json` (the schema) takes any valid token. The built-in `/docs` and `/redoc` pages are
disabled, since they would be open.

A missing or wrong token answers `401` (with `WWW-Authenticate: Bearer`), a valid token without the
right permission answers `403`. On `/ws/player` both cases close the handshake before it is accepted
(the client sees an HTTP `403`).

## Pairing a phone

1. The desktop app calls `POST /pairing` (local token). The daemon answers a 6-digit `code`,
   `expires_in` (120 seconds) and `pairing_uri`, the content of the QR code:
   `mediad://pair?v=1&host=<address>&port=<port>&code=<code>`. `host` is the address the daemon
   advertises over mDNS (`advertised_address` in `mediad/api/mdns.py`), computed again at each call.
   When that address is loopback (default `MEDIAD_HOST=127.0.0.1`, or `0.0.0.0` on a machine with no
   network), no phone can reach the daemon and `pairing_uri` is `null`. It is `null` too when mDNS is off
   (`MEDIAD_MDNS=off`, as in the Docker image: a container's own address is not the one phones reach)
   or when the address cannot be found (an IPv6 bind such as `::`); the code still works from the
   same machine. Format and security rules of the URI: [ADR 0004, QR code](../adr/0004-pairing-and-authentication.md#qr-code).
2. The phone sends `POST /pair` with `code` and `device_name` (1 to 64 characters). On success it
   gets `device_id` and `token`, and the code is burnt.

Code rules:

- Valid 120 seconds, single use, one active code at a time: a new `POST /pairing` replaces it.
- A code that is wrong, expired, burnt or never requested gets the same `401`.
- 5 wrong codes from one client IP block that IP for 5 minutes: `429` with a `Retry-After` header in
  seconds, even for the right code. The 5th wrong code still answers `401`, the next call `429`.
  A good code clears that IP's count.
- 30 wrong codes from any address cancel the active code; a new `POST /pairing` is needed.

## Revocation

`GET /devices` lists the paired devices (`id`, `name`); `DELETE /devices/{id}` revokes one (`204`,
or `404` for an unknown id). The device is removed from the database and from memory, so its next
request answers `401` and a new WebSocket handshake with its token is refused. Its
[event sockets](events.md) already open are closed with the code `1008` (policy violation); the other
clients stay connected. A revocation survives a restart.

## What is stored

Table `devices` of the [database](database.md): device id, name and the SHA-256 hash of the token,
never the token itself, kept across restarts. The pairing code and the wrong-code counts live in
memory only, so a restart drops them. All token and code comparisons use `secrets.compare_digest`,
and no token or code is written to the log ([events](configuration.md#logging)).

## Code and tests

- `mediad/api/auth.py`: `Auth` (tokens, codes, limits, devices) and `refuse` (the `401`/`403`
  answers). `create_app()` in `mediad/api/app.py` turns `Auth` into the `local_only` and `any_token`
  FastAPI dependencies and builds `pairing_uri`.
- Tests, offline, from `daemon/`: `uv run pytest tests/test_auth.py`. They cover the permissions of
  every route, the pairing flow and the URI, expiry, single use, both wrong-code limits, revocation
  and persistence across a restart.
