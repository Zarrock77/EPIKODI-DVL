# Daemon: authentication

Part of the [daemon documentation](README.md).

Every route except `GET /health` and `POST /pair` needs `Authorization: Bearer <token>`.

| Route | Device token | Local token |
|---|---|---|
| `GET /sources`, `POST /sources/{id}/scan`, `GET /sources/{id}/stream`, `GET /player`, `POST /player/play`, `/pause`, `/resume` | yes | yes |
| `POST /sources`, `DELETE /sources/{id}`, `GET /folders`, `POST /pairing`, `GET /devices`, `DELETE /devices/{id}`, `WS /ws/player` | no | yes |

`GET /openapi.json` (the schema) takes any valid token. The built-in `/docs` and `/redoc` pages are
disabled, since they would be open.

A missing or wrong token answers `401` (with `WWW-Authenticate: Bearer`), a valid token without the
right permission answers `403`. On `/ws/player` both cases close the handshake before it is accepted
(the client sees an HTTP `403`).

- **Local token**: `MEDIAD_LOCAL_TOKEN`, passed by the desktop app. If unset, the daemon generates one
  and prints `MEDIAD_LOCAL_TOKEN=<hex>` once on its standard output (development). It is never
  logged again.
- **Pairing**: `POST /pairing` creates a 6-digit code, valid 120 seconds, single use, one active code
  at a time (a new request replaces it). A code that is wrong, expired, burnt or never requested all
  answer the same `401`. Two limits on wrong codes: 5 from one client IP block that IP for 5 minutes
  (`429` with a `Retry-After` header in seconds, the right code included); 30 from any address cancel
  the active code and a new `POST /pairing` is needed. The 5th wrong code still answers `401`, the
  next call from that IP answers `429`. A good code clears the IP's count.
- **Device tokens**: random, returned once by `POST /pair`. The daemon keeps only their SHA-256 hash,
  with the device id and name, in the table `devices` of the [database](database.md) (kept across
  restarts). All comparisons use `secrets.compare_digest`.
- Code: `mediad/api/auth.py` (`Auth`, `refuse`); `create_app()` turns it into the `local_only` and
  `any_token` FastAPI dependencies.
