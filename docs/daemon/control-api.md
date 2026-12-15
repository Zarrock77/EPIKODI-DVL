# Daemon: control API reference

Part of the [daemon documentation](README.md).

How a client drives the TV: the playback commands (`POST /player/...`), the keys of the remote
(`POST /remote/key`), what each one sends to the player, the events it leads to, and every error code
of the API. It implements sections 3, 7 and 8 of [ADR 0003](../adr/0003-control-api-protocol.md).
The other routes are listed in [api.md](api.md).

The examples below were run against a real daemon (`python -m mediad`) with a stand-in player on
`/ws/player`, on 2026-12-02: the answers, messages and events are the ones it gave. `$DAEMON` is the
daemon's address (`http://192.168.1.20:8000`) and `$TOKEN` a device token
([authentication.md](authentication.md)).

## How a command travels

A seek of -10 s: the phone calls `POST /player/seek`, the daemon sends the TV app the absolute
position (`110000` ms here) and answers the phone; the position the player then reports reaches the
phone as an event.

```mermaid
sequenceDiagram
  accTitle: How a command travels
  accDescr: A seek of minus 10 seconds goes from the phone to the daemon, then to the TV app as an absolute position. The new position comes back as an event.
  participant P as Phone
  participant M as Daemon
  participant T as TV app
  P->>M: POST /player/seek {"delta_ms": -10000}
  M->>T: {"type":"seek","position_ms":110000}
  M-->>P: 200 {"status": "sent"}
  T->>M: {"type":"position",...}
  M-->>P: /ws/events playback.position
```

- The answer is `200` `{"status": "sent"}` as soon as the daemon has sent the message to the player.
  It does not carry the new state: that comes back as the player's report, then as an event on
  `/ws/events` for every client at once ([events.md](events.md)).
- A remote shows what plays from `GET /player` or the events, its image included: `artwork` in the
  playback state, `/images/{id}?size=thumb`, or `null` ([events.md](events.md)). A phone opens it with
  its own token.
- Without a registered player, every route answers `409` `player_not_connected`, and nothing is kept
  for later: a command or a key never fires once the TV app comes back.
- The daemon checks a command against what the player last reported: a seek or volume delta becomes
  an absolute value, kept in range. How the player handles each message:
  [player-channel.md](player-channel.md).

## Authentication

Every route below needs a token in `Authorization: Bearer <token>`: the local token of the desktop app,
or the device token of a paired phone. No token, a wrong one or a revoked phone gives `401`
`unauthorized`, and nothing reaches the player. `/ws/player`, where the desktop app registers as the
player, takes the local token only: a phone is refused.

| Route | Local token | Device token |
|---|---|---|
| `POST /player/play`, `/pause`, `/resume`, `/stop`, `/seek`, `/volume`, `/audio-track`, `/subtitles` | yes | yes |
| `POST /remote/key` | yes | yes |
| `GET /player`, WebSocket `/ws/events` | yes | yes |
| WebSocket `/ws/player` | yes | no |

## With the generated Dart client

The routes are in `packages/api_client` ([api-client.md](api-client.md)): `player` for the playback
commands, `remote` for the keys. The token goes in a header of the `Dio` client:

```dart
import 'package:api_client/export.dart';
import 'package:dio/dio.dart';

final api = RestClient(
  Dio(BaseOptions(baseUrl: daemon, headers: {'Authorization': 'Bearer $token'})),
);
await api.player.seek(body: const SeekRequest(deltaMs: -10000));
```

A refused command throws a `DioException`; its `response` holds the status and the error body:

```dart
try {
  await api.player.seek(body: const SeekRequest(positionMs: 0));
} on DioException catch (error) {
  final code = (error.response?.data as Map<String, dynamic>?)?['code']; // 'nothing_playing'
}
```

## Playback commands

### `POST /player/pause`, `/player/resume`, `/player/stop`

No body. The player gets `{"type": "pause"}`, `{"type": "resume"}` or `{"type": "stop"}`. Stop leaves the
media as the user would; the player then reports it stopped.

```console
$ curl -X POST $DAEMON/player/pause -H "Authorization: Bearer $TOKEN"
{"status":"sent"}
```

Dart: `api.player.pause()`, `api.player.resume()`, `api.player.stop()`.

Events: `playback.paused` or `playback.resumed` with the position; for stop, `playback.stopped` with the
reason `stopped`, then the empty `queue`.

### `POST /player/seek`

Body: exactly one of `{"position_ms": 60000}` (where to go) or `{"delta_ms": -10000}` (how far from the
last reported position). The player always gets an absolute position, kept between 0 and the duration
(while the duration is unknown, at most 9 223 372 036 854 775 ms, the longest a Dart `Duration` holds:
the desktop app ignores anything further).

```console
$ curl -X POST $DAEMON/player/seek -H "Authorization: Bearer $TOKEN" \
    -H "Content-Type: application/json" -d '{"delta_ms": -10000}'
{"status":"sent"}
```

At 120 000 ms the player gets `{"type": "seek", "position_ms": 110000}`; `{"position_ms": 9999999}` in a
464 000 ms media gives `{"type": "seek", "position_ms": 464000}`.

Dart: `api.player.seek(body: const SeekRequest(deltaMs: -10000))`.

Event: `playback.position` once the player reports where it is.

Errors: `409` `nothing_playing` while nothing plays; `422` `invalid_body` with both fields, neither, or
a negative `position_ms`:

```console
$ curl -X POST $DAEMON/player/seek -H "Authorization: Bearer $TOKEN" \
    -H "Content-Type: application/json" -d '{"position_ms": 1000, "delta_ms": 1000}'
{"detail":[{"type":"value_error","loc":["body"],"msg":"Value error, give exactly one of position_ms, delta_ms"}],"code":"invalid_body"}
```

### `POST /player/volume`

Body: exactly one of `{"level": 40}` (0 to 100), `{"delta": -5}` (-100 to 100, from the last reported
level) or `{"muted": true}`. The player always gets the whole volume, `{"type": "volume", "level": 65,
"muted": false}`: `muted` keeps the level, and a `level` or a `delta` unmutes, as a TV remote does. The
level stays between 0 and 100. The volume is the app's, so it works while nothing plays.

```console
$ curl -X POST $DAEMON/player/volume -H "Authorization: Bearer $TOKEN" \
    -H "Content-Type: application/json" -d '{"delta": -5}'
{"status":"sent"}
```

From 70: `{"delta": -5}` sends level 65, `{"muted": true}` then sends level 65 muted, `{"level": 40}`
sends level 40 unmuted.

Dart: `api.player.setVolume(body: const VolumeRequest(delta: -5))`.

Event: `volume` with `level` and `muted`, once the player reports it.

Errors: `409` `volume_unknown` before the player reported its volume (the desktop app reports it as
soon as it connects); `422` `invalid_body` with no field, several, or a value out of range.

### `POST /player/audio-track`, `POST /player/subtitles`

Body: `{"id": "2"}`, an `id` of the last `playback.tracks` event. For subtitles, `{"id": null}` turns
them off; `id` is required. The player gets `{"type": "audio_track", "id": "2"}` or
`{"type": "subtitles", "id": null}`. The id is not checked by the daemon: the player ignores one it
does not know.

```console
$ curl -X POST $DAEMON/player/subtitles -H "Authorization: Bearer $TOKEN" \
    -H "Content-Type: application/json" -d '{"id": "3"}'
{"status":"sent"}
```

Dart: `api.player.selectAudioTrack(body: const AudioTrackRequest(id: '2'))`,
`api.player.selectSubtitles(body: const SubtitlesRequest(id: null))`.

Event: `playback.tracks` with the new `audio_id` or `subtitle_id`, once the player reports it:

```json
{"type": "playback.tracks", "seq": 14,
 "audio": [{"id": "1", "language": "eng", "title": null}, {"id": "2", "language": "fre", "title": "Stereo"}],
 "subtitles": [{"id": "3", "language": "fre", "title": null}],
 "audio_id": "1", "subtitle_id": "3"}
```

Errors: `409` `nothing_playing` while nothing plays; `422` `invalid_body` without `id`, or an empty one.

### `POST /player/play`

Body: `{"url": "...", "title": "..."}`, a URL or a file path the player can open, and the title to show.
The player gets `{"type": "play", "url": ..., "title": ...}` and plays it full screen, in place of what
played. A library item is played from the TV itself for now; a body with a `media_id` comes with #163.

While a child profile is active, only the real location of a file it may see is played
([profiles.md](profiles.md#what-a-child-profile-sees)); anything else answers `404` `not_found`, and nothing
reaches the player.

Dart: `api.player.play(body: const PlayRequest(url: url, title: 'Spring'))`.

Events: `playback.started` and `queue` once the player plays it.

## The remote: `POST /remote/key`

Body: `{"key": "down"}`, one of `up`, `down`, `left`, `right`, `ok`, `back`, `home`, `play_pause`. The
player gets `{"type": "key", "key": "down"}` and handles it as the matching key of its keyboard, on
whatever screen it shows; `home` opens its Home screen
([keyboard-navigation.md](../desktop/keyboard-navigation.md#the-remote-of-a-phone)). A key needs no
media. Holding a key on the phone repeats the call; the daemon does not merge them.

```console
$ curl -X POST $DAEMON/remote/key -H "Authorization: Bearer $TOKEN" \
    -H "Content-Type: application/json" -d '{"key": "down"}'
{"status":"sent"}
$ curl -X POST $DAEMON/remote/key -H "Authorization: Bearer $TOKEN" \
    -H "Content-Type: application/json" -d '{"key": "enter"}'
{"detail":[{"type":"literal_error","loc":["body","key"],"msg":"Input should be 'up', 'down', 'left', 'right', 'ok', 'back', 'home' or 'play_pause'"}],"code":"invalid_body"}
```

Dart: `api.remote.pressKey(body: const KeyRequest(key: KeyRequestKey.down))`.

Events: none of its own; what the key does on the TV (a pause, the end of a media) gives its usual
events.

## Error codes

Every error answers `{"detail": ..., "code": ...}`; `code` is stable, `detail` is for people and may
change. With `422`, `detail` is FastAPI's list of errors, each reduced to `type`, `loc` and `msg`: what
was sent is never echoed.

```console
$ curl -X POST $DAEMON/player/pause -H "Authorization: Bearer $TOKEN"
{"detail":"no player is connected","code":"player_not_connected"}
```

The codes of the whole API, the precise ones first:

| Status | `code` | When |
|---|---|---|
| 409 | `player_not_connected` | A `POST /player/...` or `POST /remote/key` while no player is registered on `/ws/player` (or one that just left) |
| 409 | `nothing_playing` | A seek, audio track or subtitles command while nothing plays |
| 409 | `volume_unknown` | A volume change before the player reported its volume |
| 409 | `name_taken` | A profile created or renamed with the name of another one ([profiles.md](profiles.md)) |
| 409 | `last_profile` | Deleting the last profile |
| 409 | `last_adult_profile` | Deleting the last adult profile, or making it a child profile ([profiles.md](profiles.md#child-profiles-and-their-code)) |
| 409 | `no_active_profile` | A route that needs the active profile before the TV chose one |
| 502 | `share_login_refused` | `POST /sources/check` or `POST /sources`: the share answered `401` or `403` to the login given (none, wrong, or without access to the folder) |
| 502 | `not_a_share` | `POST /sources/check` or `POST /sources`: the server answered, but not as a WebDAV folder (another status, or a body that is not XML) |
| 400 | `unknown_avatar` | A profile with an avatar not listed by `GET /avatars` |
| 400 | `bad_request` | Any other `400`: a folder path that is not absolute, a stream path that is not one a scan returned |
| 401 | `unauthorized` | No token, a wrong one, or the token of a revoked phone ([authentication.md](authentication.md)) |
| 403 | `pin_required` | Leaving, changing or deleting a child profile without its code: send it in the header `X-Profile-Pin` |
| 403 | `wrong_pin` | The same, with a wrong code |
| 403 | `child_profile_active` | Creating, changing or deleting a profile while a child profile is active: leave it first |
| 403 | `forbidden` | A device token on a route for the local token only; a local folder the daemon cannot read |
| 404 | `not_found` | An unknown source, media, profile or image, or one hidden from the active child profile (a play command included), or an unknown route |
| 405 | `method_not_allowed` | A method the route does not take |
| 409 | `conflict` | Any other `409` |
| 413, 415 | `too_large`, `unsupported_format` | Not returned by any route yet: kept for the uploads of later stories (ADR 0003, section 3) |
| 416 | `range_not_satisfiable` | A `Range` outside the streamed file ([streaming.md](streaming.md)) |
| 422 | `invalid_body` | A body or query that does not match the route: a missing field, a wrong type, a value out of range |
| 429 | `too_many_attempts` | Pairing from an address blocked after wrong codes, or the code of a child profile after 5 wrong ones. `Retry-After` gives the seconds left |
| 502 | `source_unreachable` | A share that cannot be reached (unknown host, connection refused, timeout, TLS failure such as a self-signed certificate), or that answers something other than expected while streaming |
| 500 | `internal` | A bug in the daemon: the detail is only in its log |
| other | `error` | Any other status |

## Tests

[`daemon/tests/test_control_api.py`](https://github.com/Zarrock77/EPIKODI-DVL/blob/dev/daemon/tests/test_control_api.py)
covers this page with a stand-in player: listed in [run-and-test.md](run-and-test.md).
