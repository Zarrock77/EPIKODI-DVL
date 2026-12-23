# Daemon: API routes

Part of the [daemon documentation](README.md).

## Public entry points

HTTP routes (also described by the generated OpenAPI schema, served at `/openapi.json` to any valid token; there is no `/docs` page):

| Method | Path | Purpose |
|---|---|---|
| GET | `/health` | Liveness check, returns `{"status": "ok", "api_version": 1, "daemon_id": "…"}`: the major API version and the daemon id, also in the mDNS TXT record ([discovery.md](discovery.md)). Open, no authentication. |
| POST | `/pairing` | Start a pairing: `{"code": "123456", "expires_in": 120, "pairing_uri": "mediad://pair?v=1&host=...&port=...&code=123456"}`. `pairing_uri` (the QR code content) is `null` when the daemon only listens on loopback, when mDNS is off (a container) or when its address cannot be found. Local token only, see [authentication.md](authentication.md#pairing-a-phone). |
| POST | `/pair` | Body `code`, `device_name` (1 to 64 characters). Open. `200` with `{"device_id", "token"}`, `401` for a wrong, expired or missing code, `429` for a blocked address. |
| GET | `/devices` | Paired devices (`id`, `name`). Local token only. |
| DELETE | `/devices/{device_id}` | Revoke a device: `204`, or `404`. Local token only. |
| POST | `/sources/check` | Check a source without saving it (local token only), same body as `POST /sources`. `204` when it would be saved; otherwise the error `POST /sources` would answer. For a share, one `PROPFIND` (`Depth: 1`) with its login: `502` with `share_login_refused`, `source_unreachable` or `not_a_share` and one fixed `detail` per code ([ADR 0009](../adr/0009-network-share-protocol.md)). |
| POST | `/sources` | Save a source (local token only). Body below. Runs the checks of `POST /sources/check` first, so a share that fails is not saved. Answers `201` with the source and starts its index in the background (follow it with `GET /sources/{id}/index`). |
| GET | `/folders?path=...` | Folder picker for a local source (local token only): the sub folders of `path`, an absolute folder of the machine, or the roots (drives on Windows, `/` elsewhere) without `path`. Never lists or reads a file. Answer below. |
| GET | `/sources` | The saved sources, oldest first. Never returns the login. A source of kind `extension` holds the videos of a `source` extension; its `url` is empty. |
| DELETE | `/sources/{source_id}` | Remove a source and, by cascade, its media rows: `204`, `404` for an unknown id, `409` while it is being indexed, or for the source of an extension (removed with the extension). Local token only. |
| POST | `/sources/{source_id}/index` | Start indexing the source in the background: `202` with the progress, `409` if already running. See [indexing.md](indexing.md). |
| GET | `/sources/{source_id}/index` | Progress: `state` (`idle`, `running`, `done`, `failed`), `found`, `added`, `modified`, `deleted`, `renamed`, `to_review` (files of the source no rule recognised), `error`, and `enrichment` (`state`, `matched`, `not_found`, `left`), the TMDB run that follows: see [enrichment.md](enrichment.md). |
| GET | `/sources/{source_id}/stream?path=...` | Stream one file of the source, with `Range` support. Details in [streaming.md](streaming.md). |
| POST | `/player/play` | Forward a play command to the registered player. Body: `url`, `title`. Answers `200` with `{"status": "sent"}`, or `404` for what the active child profile may not see ([control-api.md](control-api.md#post-playerplay)). |
| POST | `/player/pause`, `/player/resume`, `/player/stop` | Pause, resume or stop the media of the registered player. No body. Answers `200` with `{"status": "sent"}`. |
| POST | `/player/seek` | Body: exactly one of `{"position_ms": 60000}` or `{"delta_ms": -10000}`. `409` `nothing_playing` while nothing plays. How a delta is computed: [control-api.md](control-api.md#post-playerseek). |
| POST | `/player/volume` | Body: exactly one of `{"level": 40}` (0 to 100), `{"delta": -5}` (-100 to 100) or `{"muted": true}`. `409` `volume_unknown` before the player reported its volume. |
| POST | `/player/audio-track` | Body: `{"id": "2"}`, an id of the `playback.tracks` event. `409` `nothing_playing` while nothing plays. |
| POST | `/player/subtitles` | Body: `{"id": "3"}`, or `{"id": null}` to turn them off (`id` is required). `409` `nothing_playing` while nothing plays. |
| POST | `/remote/key` | A key of the phone's remote, relayed to the player. Body: `{"key": "down"}`, one of `up`, `down`, `left`, `right`, `ok`, `back`, `home`, `play_pause` (anything else is a `422`). Never queued: without a player it is a `409` `player_not_connected`. See [control-api.md](control-api.md#the-remote-post-remotekey). |
| GET | `/player` | `{"connected": bool, "state": ..., "volume": ..., "queue": ...}`: whether a player is registered, what it plays (`null` when nothing plays; its `artwork` is the small poster URL, or `null`), its last volume (`null` before the first report) and the queue. The same state as the snapshot of `/ws/events`. |
| GET | `/movies` | The present movies, paginated: `id`, `title`, `year`, `media_id`, `stream_url`, `added_at`, `progress`, `poster`, and the page's `attribution`. `sort` is `title` (without leading article, default), `year` or `added_at`. |
| GET | `/movies/{movie_id}` | One movie, same fields plus its metadata: `runtime_ms`, `overview`, `age_rating`, `rating`, `genres`, `cast` (`name`, `character`), `match`, `attribution`, `poster_large` and `backdrop`, and for a video of an extension `license`, `author` and `extension` (its name), `null` for a file; its `stream_url` is its `https` address ([indexing.md](indexing.md#videos-of-an-extension)). `404` `not_found`. |
| GET | `/series` | The series with at least one present episode, paginated: `id`, `title`, `year`, `season_count`, `episode_count`, `added_at` (of its newest present episode file), `poster`, and the page's `attribution`. Same `sort` values. |
| GET | `/series/{series_id}` | One series with its `poster`, its metadata (`overview`, `age_rating`, `rating`, `genres`, `cast`, `match`, `attribution`, `poster_large`, `backdrop`) and its `seasons` (`id`, `number`, `title`, `overview`, `episode_count`, `poster`; season `0` is the specials). |
| GET | `/seasons/{season_id}/episodes` | The present episodes of a season by number, paginated: `id`, `number`, `title`, `overview`, `air_date`, `media_id`, `stream_url`, `progress`, and the page's `attribution`. |
| GET | `/images/{image_id}?size=thumb\|large` | One cached image, `Cache-Control` of a year; `404` `not_found` when it was never fetched or was evicted. See [image-cache.md](image-cache.md). |
| GET | `/media` | The present files by path, paginated: `media_id`, `path`, `stream_url`, `to_review`. `to_review=true` keeps the files no rule recognised (#104). |
| GET | `/media/{media_id}/subtitles` | The subtitle files next to a present video: `id`, `language`, `forced`, `hearing_impaired`, `format`, `file_name`, `url` (the daemon stream route); `404` `not_found` for an unknown or missing video. See [subtitles.md](subtitles.md). |
| GET | `/continue-watching` | The movies and episodes the active profile stopped in the middle of, last saved first, paginated, with the page's `attribution`; `409` `no_active_profile` before the TV chose a profile. Fields in [progress.md](progress.md#what-the-api-shows). Not a plural noun on purpose (exception to ADR 0003, section 2): it is named after the home screen row; keep the name. |
| GET | `/profiles` | The profiles, in creation order: `id`, `name`, `avatar` (`null`: the initial), `avatar_url`, `created_at`, `is_child`, `max_age_rating`. Any token. |
| POST | `/profiles` | Create a profile. Body: `name`, optional `avatar`; for a child profile, `is_child`, `max_age_rating` (0, 10, 12 or 16) and `pin` (4 digits). `201` with the profile. Refused while a child profile is active. Local token only. |
| PATCH | `/profiles/{profile_id}` | Change a profile. Same body: every field is what the profile should be, but a missing `pin` keeps the code. A child profile needs its code in the header `X-Profile-Pin`. Refused while a child profile is active. Local token only. |
| DELETE | `/profiles/{profile_id}` | Delete a profile and its data: `204`, or `409` `last_profile` or `last_adult_profile`. Same code and same refusal as a change. Local token only. |
| GET | `/profiles/active` | The profile active for every client, or `409` `no_active_profile`. Any token. |
| POST | `/profiles/{profile_id}/activate` | Make a profile active: `200` with it. Leaving a child profile needs its code in the header `X-Profile-Pin`. Rules: [profiles.md](profiles.md#child-profiles-and-their-code). Local token only. |
| GET | `/profiles/{profile_id}/settings` | The settings of a profile (theme, subtitle style), defaults included. Any token. Keys and rules: [profiles.md](profiles.md#settings-of-a-profile). |
| PATCH | `/profiles/{profile_id}/settings` | Change some settings: only the keys sent change, `null` resets one; an unknown key or value is a `422`. Publishes `profile.settings_changed`. Local token only. |
| GET | `/avatars` | The avatars shipped with the daemon: `name`, `label`, `url`. Any token. |
| GET | `/avatars/{name}` | One avatar image (SVG). Any token. Rules and licences: [profiles.md](profiles.md). |
| GET | `/extensions` | `{"items": [...]}`: `id`, `name`, `version`, `type`, `state`, `permissions` of each installed extension, and `failure`: why it last failed (`{reason, detail, at}`, or `null`), also once it runs again ([failures](extension-runtime.md#failures)). Any token. |
| POST | `/extensions` | Multipart: `package` (the `.dvlx` file), `permissions` (repeated, the ones the user accepted) and, optional, `sha256` (the one `POST /extensions/inspect` gave). Local token only. `201` with the extension, `running`; `422` `invalid_package` with every problem as `{"loc", "msg"}`, `permissions_not_accepted`, or `package_changed` (not the package of that `sha256`); `409` already installed; `413` over 10 MB; `502` it did not start; `503` `runtime_missing`. See [extension-runtime.md](extension-runtime.md). |
| POST | `/extensions/inspect` | Multipart: `package`. Local token only. What the package asks for, before it is installed: `id`, `name`, `version`, `author`, `description`, `type`, `permissions`, `installed_version` (`null` when it is not installed yet), and `sha256`, the digest of the package to send with the installation. Nothing is installed, run nor kept. `422` `invalid_package` and `413` as above. See [extension-runtime.md](extension-runtime.md#lifecycle). |
| POST | `/extensions/{id}/start`, `/extensions/{id}/stop` | Local token only. The extension with its new state; `404` unknown id. |
| DELETE | `/extensions/{id}` | Local token only. Stops it and deletes its rows, code and data. `204`; `404` unknown id. |
| GET | `/extensions/{id}/settings` | `{"items": [...]}`: the settings its manifest declares, in order: `id`, `type` (`text`, `number`, `choice`), `label`, `value`, `default`, and `min`, `max` (a number) or `choices` (`{value, label}`). Any token. `404` unknown id; `502` its files are damaged. See [extension-runtime.md](extension-runtime.md#settings). |
| PATCH | `/extensions/{id}/settings` | A JSON object `{setting id: value}`: only the settings sent change, `null` gives one its default. Local token only. The settings as `GET` gives them; `422` `invalid_body` with one `{"type": "setting", "loc": ["body", id], "msg"}` per refused setting, and nothing saved; `404` unknown id. |
| GET | `/widgets` | `{"items": [...]}`: the home-screen cards of the running extensions that hold `widget`: `extension_id`, `name`, `blocks`, `updated_at`, `stale`. Any token. See [widgets.md](widgets.md#api). |
| POST | `/widgets/{extension_id}/actions/{action_id}` | Runs an action of a card (`widget.action`), and answers once the card was asked again. Local token only. `204`; `404` unknown extension or action; `502` the extension failed. |
| GET | `/extensions/{id}/assets/{name}` | An image of the `assets/` folder of the package (`image/png`, `image/jpeg`), and no other file. Any token. `404` otherwise. |
| WebSocket | `/ws/player` | Where the desktop app registers as the player. Protocol in [player-channel.md](player-channel.md). |
| WebSocket | `/ws/events` | Real-time state for any client (local or device token): a snapshot, then every event. See [events.md](events.md). |

Source body (`POST /sources`): `kind` (`local` or `webdav`), `url` (the share URL, or the folder of
a local source), `name` (1 to 64 characters, shown to the user), `content` (`movies`, `series` or
`mixed`, see [data-model.md](data-model.md)), and for a share only, optional `username` and
`password`. A share URL is saved without its surrounding spaces and trailing slashes. A source as answered and listed: `id` (text), `kind`, `url`, `name`, `content` and
`last_scan_at` (end of the last complete index, ISO 8601 UTC, `null` before). Sources are kept in the
database across restarts, a share login encrypted ([credentials.md](credentials.md)). It is never
returned.

Folder listing: `path` (the folder listed, `null` for the roots), `parent` (the folder above, `null`
at a root: list the roots instead) and `folders`, each with `name` and an absolute `path` that can
be listed again or saved as the `url` of a local source. `400` for a relative `path`, `404` for a
missing folder or a file, `403` for a folder the daemon cannot list.

Lists (ADR 0003, section 4) answer `{"items", "total", "limit", "offset"}`: `limit` 1 to 200
(default 50), `offset` from 0, `order` `asc` (default) or `desc`. They only hold files that are
present (`media.status = 'ok'`). `stream_url` is the daemon route that streams the file: a client
never builds a path or an id itself. Any token may read them. While a child profile is active, every route
that gives content leaves out what it may not see: the lists and their `total`, and a `404` for one item, its
subtitles, its images and its stream ([profiles.md](profiles.md#what-a-child-profile-sees)). `progress` is where the active profile
stands in the file: `resume_position_ms` (`null`: start from the beginning), `duration_ms` and
`watched` ([progress.md](progress.md)). A metadata value that TMDB, or the extension that completed the item, did not give is `null` (an empty list for `genres` and `cast`); `attribution` is the notice to display with the data (of TMDB or of the extension), `null` when the answer holds none ([enrichment.md](enrichment.md#attribution)). Images are daemon URLs too (`/images/{id}?size=thumb` for `poster`, `size=large` for `poster_large` and `backdrop`), `null` when there is none ([image-cache.md](image-cache.md)). Where the rows come from:
[catalogue.md](catalogue.md).

## Errors

Every error answers `{"detail": ..., "code": ...}` (ADR 0003, section 3). `code` is stable: each
status has its own (`unauthorized` for 401, `invalid_body` for 422, with FastAPI's list of errors in
`detail`, each reduced to `type`, `loc` and `msg`: what was sent is never echoed, so a password cannot
come back in an error), and some answers carry a more precise one (`player_not_connected`,
`last_profile`...). The full list, and when each code is returned:
[control-api.md](control-api.md#error-codes).

`401`/`403` as described in [authentication.md](authentication.md), `429` for a blocked pairing address or a child profile whose code was tried too often. `409` when a `POST /player/...` route or `POST /remote/key` finds no registered player (or one that just left), `404` for an unknown source, `502` when a share fails its check (`share_login_refused`,
`source_unreachable`, `not_a_share`) or cannot be reached while streaming, `422` for an invalid body (a missing or unknown `kind` or `content`, an
empty `name`, a share URL that is not plain `http(s)`, a login written inside the URL or given to a
local source, a local folder that is relative, missing or unreadable (these location checks answer
one sentence in `detail`), or a play body with an empty
`url` or no `title`).
