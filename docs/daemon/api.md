# Daemon: API routes

Part of the [daemon documentation](README.md).

## Public entry points

HTTP routes (also described by the generated OpenAPI schema, served at `/docs` and `/openapi.json`):

| Method | Path | Purpose |
|---|---|---|
| GET | `/health` | Liveness check, returns `{"status": "ok"}`. Open, no authentication. |
| POST | `/pairing` | Start a pairing: `{"code": "123456", "expires_in": 120}`. Local token only. |
| POST | `/pair` | Body `code`, `device_name`. Open. `200` with `{"device_id", "token"}`, `401` for a wrong, expired or missing code. |
| GET | `/devices` | Paired devices (`id`, `name`). Local token only. |
| DELETE | `/devices/{device_id}` | Revoke a device: `204`, or `404`. Local token only. |
| POST | `/sources` | Register a source. Body: `url`, optional `username` and `password`. Answers `201` with `id` and `url`. |
| GET | `/sources` | List the registered sources (`id`, `url`). Never returns the password. |
| POST | `/sources/{source_id}/scan` | Walk the source and return its video files. |
| POST | `/sources/{source_id}/index` | Start indexing the source in the background: `202` with the progress, `409` if already running. See [indexing.md](indexing.md). |
| GET | `/sources/{source_id}/index` | Progress: `state` (`idle`, `running`, `done`, `failed`), `found`, `added`, `modified`, `deleted`, `renamed`, `error`. |
| GET | `/sources/{source_id}/stream?path=...` | Stream one file of the source, with `Range` support. Details in [streaming.md](streaming.md). |
| POST | `/player/play` | Forward a play command to the registered player. Body: `url`, `title`. Answers `200` with `{"status": "sent"}`. |
| POST | `/player/pause`, `/player/resume` | Pause or resume the video of the registered player. No body. Answers `200` with `{"status": "sent"}`. |
| GET | `/player` | `{"connected": bool, "state": ..., "volume": ..., "queue": ...}`: whether a player is registered, what it plays (`null` when nothing plays), its last volume (`null` before the first report) and the queue. The same state as the snapshot of `/ws/events`. |
| WebSocket | `/ws/player` | Where the desktop app registers as the player. Protocol in [player-channel.md](player-channel.md). |
| WebSocket | `/ws/events` | Real-time state for any client (local or device token): a snapshot, then every event. See [events.md](events.md). |

Scan response: `source`, `items` (each with `path` relative to the share root, `size`, `kind`,
`title`, `year`, `season`, `episode` and `metadata`, which is `null` when no match or no TMDB
answer), `errors` (skipped folders), `tmdb` (`ok`, `no_token`, or `unavailable`) and `attribution`
(the TMDB notice the UI must display).

## Errors

`401`/`403` as described in [authentication.md](authentication.md), `429` for a blocked pairing address. `409` when `POST /player/play`, `/pause` or `/resume` finds no registered player (or one that just left), `404` for an unknown source, `502` when the share cannot be reached or answers something
other than a WebDAV listing, `422` for an invalid body (a URL that is not plain `http(s)`, or a login
written inside the URL, or a play body with an empty `url` or no `title`).
