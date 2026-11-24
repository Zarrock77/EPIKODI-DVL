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
| GET | `/sources/{source_id}/index` | Progress: `state` (`idle`, `running`, `done`, `failed`), `found`, `added`, `modified`, `deleted`, `renamed`, `to_review` (files of the source no rule recognised), `error`. |
| GET | `/sources/{source_id}/stream?path=...` | Stream one file of the source, with `Range` support. Details in [streaming.md](streaming.md). |
| POST | `/player/play` | Forward a play command to the registered player. Body: `url`, `title`. Answers `200` with `{"status": "sent"}`. |
| POST | `/player/pause`, `/player/resume` | Pause or resume the video of the registered player. No body. Answers `200` with `{"status": "sent"}`. |
| GET | `/player` | `{"connected": bool, "state": ...}`: whether a player is registered, and its last report (`null` before the first one). |
| GET | `/movies` | The present movies, paginated: `id`, `title`, `year`, `media_id`, `stream_url`, `added_at`. `sort` is `title` (without leading article, default), `year` or `added_at`. |
| GET | `/movies/{movie_id}` | One movie, same fields; `404` `not_found`. |
| GET | `/series` | The series with at least one present episode, paginated: `id`, `title`, `year`, `season_count`, `episode_count`. Same `sort` values (`added_at`: newest episode). |
| GET | `/series/{series_id}` | One series with its `seasons` (`id`, `number`, `episode_count`; season `0` is the specials). |
| GET | `/seasons/{season_id}/episodes` | The present episodes of a season by number, paginated: `id`, `number`, `title`, `media_id`, `stream_url`. |
| GET | `/media` | The present files by path, paginated: `media_id`, `path`, `stream_url`, `to_review`. `to_review=true` keeps the files no rule recognised (#104). |
| GET | `/profiles` | The profiles, in creation order: `id`, `name`, `avatar` (`null`: the initial), `avatar_url`, `created_at`. Any token. |
| POST | `/profiles` | Create a profile. Body: `name`, optional `avatar`. `201` with the profile. Local token only. |
| PATCH | `/profiles/{profile_id}` | Change a profile. Body: `name` and `avatar` (a missing `avatar` is `null`). Local token only. |
| DELETE | `/profiles/{profile_id}` | Delete a profile and its data: `204`, or `409` `last_profile`. Local token only. |
| GET | `/profiles/active` | The profile active for every client, or `409` `no_active_profile`. Any token. |
| POST | `/profiles/{profile_id}/activate` | Make a profile active: `200` with it. Local token only. |
| GET | `/avatars` | The avatars shipped with the daemon: `name`, `label`, `url`. Any token. |
| GET | `/avatars/{name}` | One avatar image (SVG). Any token. Rules and licences: [profiles.md](profiles.md). |
| WebSocket | `/ws/player` | Where the desktop app registers as the player. Protocol in [player-channel.md](player-channel.md). |

Lists (ADR 0003, section 4) answer `{"items", "total", "limit", "offset"}`: `limit` 1 to 200
(default 50), `offset` from 0, `order` `asc` (default) or `desc`. They only hold files that are
present (`media.status = 'ok'`). `stream_url` is the daemon route that streams the file: a client
never builds a path or an id itself. Any token may read them. Where the rows come from:
[catalogue.md](catalogue.md).

Scan response: `source`, `items` (each with `path` relative to the share root, `size`, `kind`,
`title`, `year`, `season`, `episode` and `metadata`, which is `null` when no match or no TMDB
answer), `errors` (skipped folders), `tmdb` (`ok`, `no_token`, or `unavailable`) and `attribution`
(the TMDB notice the UI must display).

## Errors

Every error answers `{"detail": ..., "code": ...}` (ADR 0003, section 3): `code` is `unauthorized`
(401), `forbidden` (403), `not_found` (404), `method_not_allowed` (405), `conflict` (409),
`range_not_satisfiable` (416), `too_many_attempts` (429), `source_unreachable` (502), `invalid_body`
(422, with FastAPI's list of errors in `detail`), `internal` (500), and `error` for any other status.
Some answers carry a more precise code instead of the one of their status: `name_taken` (409, a
profile already has that name), `last_profile` (409, the last profile cannot be deleted),
`no_active_profile` (409, the TV has not chosen a profile yet) and `unknown_avatar` (400).

`401`/`403` as described in [authentication.md](authentication.md), `429` for a blocked pairing address. `409` when `POST /player/play`, `/pause` or `/resume` finds no registered player (or one that just left), `404` for an unknown source, `502` when the share cannot be reached or answers something
other than a WebDAV listing, `422` for an invalid body (a URL that is not plain `http(s)`, or a login
written inside the URL, or a play body with an empty `url` or no `title`).
