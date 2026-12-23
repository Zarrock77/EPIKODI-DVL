# Daemon: real-time events

Part of the [daemon documentation](README.md).

`/ws/events` tells every client what the media center is doing, as it happens, so that a phone shows
what plays without asking. It implements section 6 of
[ADR 0003](../adr/0003-control-api-protocol.md).

## Connect

Open a WebSocket on `/ws/events` with the local token or a device token in the `Authorization`
header (see [authentication.md](authentication.md)); without a valid token the handshake is refused.
The channel only sends: whatever a client writes on it is ignored.

Every message is a JSON text frame with a `type` and a `seq`. `seq` grows by one for each event, so a
client that sees a gap knows it missed one: it reconnects (or reads `GET /player`). Missed events are
not replayed.

## The snapshot

The first message of every connection, reconnections included, is a `snapshot` of the whole state.
Its `seq` is the one of the last event published, so the next event is `seq + 1`. The client replaces
what it knew with it.

```json
{
  "type": "snapshot",
  "seq": 41,
  "player_connected": true,
  "playback": {"media_id": "42", "title": "Spring", "kind": "movie",
               "position_ms": 120000, "duration_ms": 464000, "playing": true,
               "tracks": {"audio": [{"id": "1", "language": "eng", "title": null}],
                          "subtitles": [{"id": "3", "language": "fra", "title": null}],
                          "audio_id": "1", "subtitle_id": null},
               "artwork": "/images/7?size=thumb"},
  "volume": {"level": 70, "muted": false},
  "queue": {"items": [{"media_id": "42", "title": "Spring"}], "index": 0},
  "profile_id": 1
}
```

- `playback` is `null` when nothing plays. `media_id`, `title` and `kind` are `null` while the player
  only reports a position (it has not said what it plays). `tracks` is `null` until the player reports
  them for this media (the same fields as `playback.tracks` below).
- `artwork` is the small poster of what plays (`/images/{id}?size=thumb`, opened with any token): the
  poster of the film, or of the series for an episode. It is found when the media starts and is `null`
  without a poster, outside the library, or if the database cannot be read. `playback.started` carries
  the same value. No music covers yet (#125). The image may answer 404 when it is not in the cache: show
  a placeholder.
- `volume` is `null` until the player reports one; the last value is kept when the player leaves.
- `queue` holds the item that plays, or nothing (`"items": [], "index": null`).
- `profile_id` is the active profile ([profiles.md](profiles.md#active-profile)), `null` before the TV chose one.

`GET /player` gives the same state: `connected`, `state` (the `playback` above), `volume` and `queue`
(see [api.md](api.md)).

## Events

| `type` | Sent when | Example |
|---|---|---|
| `player.connected` | The desktop app registers on `/ws/player` | `{"type": "player.connected", "seq": 1}` |
| `player.disconnected` | It leaves | `{"type": "player.disconnected", "seq": 9}` |
| `playback.started` | A media starts. When it replaces one that played, `playback.stopped` (reason `stopped`) comes first | `{"type": "playback.started", "seq": 2, "media_id": "42", "title": "Spring", "kind": "movie", "duration_ms": 464000, "artwork": "/images/7?size=thumb"}` |
| `playback.paused`, `playback.resumed` | Pause or resume | `{"type": "playback.paused", "seq": 4, "position_ms": 1500}` |
| `playback.position` | About once per second while playing, and after a seek | `{"type": "playback.position", "seq": 3, "position_ms": 1000, "duration_ms": 464000}` |
| `playback.stopped` | Stopped by the user, end of the media, or an error | `{"type": "playback.stopped", "seq": 7, "reason": "ended", "position_ms": 464000}` |
| `playback.tracks` | The player reports the tracks of the media, or a new selection | `{"type": "playback.tracks", "seq": 4, "audio": [{"id": "1", "language": "eng", "title": null}], "subtitles": [{"id": "3", "language": "fra", "title": null}], "audio_id": "1", "subtitle_id": null}` |
| `playback.error` | The player cannot open or decode the media | `{"type": "playback.error", "seq": 6, "code": "decode", "detail": "the audio track cannot be read"}` |
| `volume` | Volume or mute changed | `{"type": "volume", "seq": 5, "level": 40, "muted": false}` |
| `queue` | The queue changed (a media starts or stops) | `{"type": "queue", "seq": 8, "items": [], "index": null}` |
| `profile.changed` | The active profile is another one (activated, or the previous one was deleted), or was itself changed (renamed, or made a child). The client reads `GET /profiles/active` and what it shows of the library again | `{"type": "profile.changed", "seq": 11, "profile_id": 2}` |
| `extension.changed` | An extension is installed, starts, stops, fails or is removed | `{"type": "extension.changed", "seq": 12, "extension_id": "org.dvl.weather", "state": "running"}` (`installed`, `running`, `stopped`, `failed`, `removed`). With `failed`, also `failure`: `{"reason", "detail", "at"}` ([failures](extension-runtime.md#failures)). A restart after a failure publishes nothing |
| `widget.changed` | The home-screen card of an extension appears, changes, turns stale or goes. The client reads `GET /widgets` again ([widgets.md](widgets.md)) | `{"type": "widget.changed", "seq": 13, "extension_id": "org.dvl.weather"}` |
| `profile.settings_changed` | `PATCH /profiles/{profile_id}/settings` changed at least one key of a profile. The client reads `GET /profiles/{profile_id}/settings` again (the TV applies the theme of the active profile) | `{"type": "profile.settings_changed", "seq": 10, "profile_id": 1}` |

`reason` is `stopped`, `ended` or `error`. The reason `error` also covers a player that disconnects,
or is replaced by a newer registration, while something plays: it gives `playback.stopped` with the
reason `error`, then the empty
`queue` (and `player.disconnected` when it left).

The `playback.*`, `player.*`, `volume` and `queue` events come from the reports of the player (see [player-channel.md](player-channel.md)): the
daemon checks each report, updates its state and publishes the matching event. The rate of
`playback.position` is the report rate of the player.

A typical playback, as a client sees it:

```text
snapshot            seq 0   player_connected false
player.connected    seq 1
playback.started    seq 2   media_id "42", title "Spring"
queue               seq 3   one item, index 0
playback.position   seq 4   position_ms 1000
playback.paused     seq 5   position_ms 1500
playback.resumed    seq 6   position_ms 1500
playback.position   seq 7   position_ms 90000 (after a seek)
playback.stopped    seq 8   reason "stopped"
queue               seq 9   empty
```

The other event types of the ADR (`library.changed`, `scan.progress`) are added by the stories that produce them.

## Extensions

An extension that holds `playback.read` is told `playback.started`, `playback.paused`,
`playback.resumed` and `playback.stopped` over its own pipe, not over `/ws/events`: see
[extension-runtime.md](extension-runtime.md#protocol).

## A slow client

Each client has its own queue of 256 events. Publishing never waits for a client: one whose queue is
full, or that does not accept a message within 5 seconds (a phone asleep, a full network buffer), is
closed with the code `1013` ("try again later") and the others go on. When it reconnects it
gets a new snapshot.

## A revoked device

`DELETE /devices/{id}` closes every `/ws/events` socket of that device with the code `1008` (policy
violation); the other devices and the desktop app stay connected. Its token is refused at the next
handshake (see [authentication](authentication.md#revocation)).

## Code and tests

- `mediad.playback.events.EventHub`: numbers the events, holds one queue per client and serves
  `/ws/events`.
- `mediad.playback.player.PlayerChannel`: turns the player reports into the state and the events.
- `profile.changed` and `profile.settings_changed` are published by the profile routes
  (`mediad/api/profiles.py`), tested in `daemon/tests/test_profiles.py`.
- `daemon/tests/test_events.py`: the handshake, the snapshot in each state, a whole playback (order
  and `seq` without a gap), several clients, a reconnection during a playback, a client that does not
  read, a revoked device closed with `1008` while the others stay, and messages from a client ignored.
  Offline, with a fake player on `/ws/player`.
  The test client is opened with `with`, so that every WebSocket session runs on one event loop,
  as under uvicorn: `EventHub` queues are `asyncio` queues, which do not wake a loop running in
  another thread, so a client not entered could wait forever for an event (#341).
