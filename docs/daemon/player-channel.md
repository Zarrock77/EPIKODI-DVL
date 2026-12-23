# Daemon: player channel

Part of the [daemon documentation](README.md).

All messages are JSON text frames with a `type` field. The connection itself is the registration:
there is no hello message; the handshake needs the local token (see [authentication.md](authentication.md)).

| Direction | Message | Meaning |
|---|---|---|
| daemon to player | `{"type": "play", "url": "...", "title": "..."}` | Open this media full screen. `url` is an http URL or a file path the player can open; a new `play` replaces the video that is playing. |
| daemon to player | `{"type": "pause"}`, `{"type": "resume"}` | Pause or resume the video that is playing. Ignored when nothing plays. The next `position` report carries the new `playing` flag. |
| daemon to player | `{"type": "stop"}` | Leave the media, as the user would. The player answers `stopped` with the reason `stopped`. Ignored when nothing plays. |
| daemon to player | `{"type": "seek", "position_ms": 60000}` | Go to this position. Always absolute and within the media: the daemon turns a relative seek into a position (see below). The player answers with a `position` report. |
| daemon to player | `{"type": "volume", "level": 40, "muted": false}` | Set the volume (0 to 100) and the mute, always both. The player answers with a `volume` report. |
| daemon to player | `{"type": "audio_track", "id": "2"}` | Play the audio track with this id, an `id` of the last `tracks` report. |
| daemon to player | `{"type": "subtitles", "id": "3"}`, `{"type": "subtitles", "id": null}` | Show the subtitles with this id, or none. |
| daemon to player | `{"type": "key", "key": "down"}` | A key of the remote on a phone: `up`, `down`, `left`, `right`, `ok`, `back`, `home` or `play_pause`. The player handles it as the matching key of its keyboard, on whatever screen it shows. |
| player to daemon | `{"type": "started", "media_id": "42", "title": "Spring", "kind": "movie", "duration_ms": 464000}` | A media starts (it replaces the one that played). `media_id` is the library id, or `null` for a media outside the library (a cast). `kind` is a short word such as `movie`, `episode` or `video`. `duration_ms` is `0` until known. |
| player to daemon | `{"type": "paused", "position_ms": 1500}`, `{"type": "resumed", "position_ms": 1500}` | Pause or resume, with the position at that moment. Ignored when nothing plays. |
| player to daemon | `{"type": "position", "position_ms": 12000, "duration_ms": 90000, "playing": true}` | Where the player is. Sent when the second or the `playing` flag changes (about once per second), after a seek, and again after a reconnection. `duration_ms` is `0` until known. |
| player to daemon | `{"type": "stopped", "reason": "ended", "position_ms": 464000}` | The media is over: `reason` is `stopped` (by the user), `ended` or `error`. Ignored when nothing plays. |
| player to daemon | `{"type": "error", "code": "decode", "detail": "the audio track cannot be read"}` | The player cannot open or decode the media. `code` is a short word, `detail` a sentence (at most 500 characters). Send `stopped` with the reason `error` too if playback ends. |
| player to daemon | `{"type": "volume", "level": 70, "muted": false}` | The volume (0 to 100) or the mute changed, and once after connecting. |
| player to daemon | `{"type": "tracks", "audio": [{"id": "1", "language": "eng", "title": null}], "subtitles": [], "audio_id": "1", "subtitle_id": null}` | The tracks of the media and the selected ones: send it after `started`, once the tracks are known, and again when they or the selection change. `language` and `title` are `null` when unknown; `audio_id` is `null` with no audio, `subtitle_id` when the subtitles are off. At most 100 tracks of each kind. Ignored when nothing plays. |

The daemon ignores a message that is not JSON or does not match this shape (wrong `type`, negative
value, a time of 2^63 ms or more, which SQLite cannot store) and keeps the connection. The desktop app does the same with commands it does not know.
A report of a player that was replaced by a newer one is ignored.

## Commands from the API

Each command comes from a `POST /player/...` route or `POST /remote/key`, called by the desktop app or
by a paired phone ([control-api.md](control-api.md), the reference with examples). The daemon checks it against what the player last reported, then sends the
message above:

- with no player registered, every route answers `409` `player_not_connected`;
- `seek`, `audio_track` and `subtitles` need a media: while nothing plays they answer `409`
  `nothing_playing`;
- a seek by `delta_ms` starts from the last reported position; any seek is kept between 0 and the
  duration (no upper bound while the duration is `0`);
- a volume change sends the whole volume, computed from the last `volume` report: `muted` keeps the
  level, a `level` or a `delta` unmutes, as a TV remote does, and the level stays between 0 and 100.
  Before the first `volume` report it answers `409` `volume_unknown`;
- a track id is not checked against the last `tracks` report: the player ignores an id it does not
  know;
- a key (`POST /remote/key`) needs no media; it is sent at once or refused, never queued, so a key
  pressed while the TV app is away does not fire once it is back.

The answer is `200` `{"status": "sent"}` as soon as the message is sent; the new state comes back as
the report of the player, then as an event for every client.

The daemon keeps what these reports say (the media, its position, whether it plays, the volume)
for `GET /player`, and publishes each one as an event on `/ws/events`
([events.md](events.md)). A `position` report with no `started` before it is still accepted: the
media is then unknown (`media_id`, `title` and `kind` are `null`). Once a player has sent `started`,
a `position` while nothing plays is a late one (sent before its `stopped`) and is ignored. When the player disconnects, or a
newer one registers, while something plays, the daemon publishes `playback.stopped` with the reason
`error`.

From the same reports, the daemon saves the position of a library media (`media_id` given) for the
active profile, about every 10 seconds and on pause and stop, so it can be resumed: see
[progress.md](progress.md). For that the `media_id` of `started` must be the `media_id` the
catalogue returned, as text.

Python entry points:

- `mediad.api.app.create_app(local_token, ...)`: builds the application and opens its database
  (in memory unless `db_path` is given). The local token is required (and must not be empty). Other
  parameters let tests inject a TMDB token, HTTP transports for WebDAV and TMDB, a registrar and a
  clock (for the code expiry and the interval between two progress saves).
- `mediad.api.app.create_app_from_settings(settings)`: used in production, from the
  [settings](configuration.md) read by `mediad.config.load()`.
- `mediad.library.webdav.list_dir()` and `walk()`: WebDAV listing and recursive walk.
- `mediad.library.recognize.recognize()`, `is_video()`: file name recognition.
- `mediad.library.tmdb.Tmdb`: the TMDB client of the enrichment; raises `TmdbUnavailable` on failure.
- `mediad.playback.player.PlayerChannel`: the registered player, the commands sent to it (`send`,
  `seek`, `set_volume`, `select_audio_track`, `select_subtitles`), and the playback state, tracks,
  volume and queue built from its reports (`Playback`, `Tracks`, `Volume`, `Queue`). A refused
  command raises `CommandRefused`, which the API answers with `409` and its `code`.
- `mediad.profiles.progress.ProgressRecorder`: saves the position of what plays from the events of
  the channel ([progress.md](progress.md)).
- `mediad.playback.events.EventHub`: the `/ws/events` channel ([events.md](events.md)). `mediad.api.app.PlayRequest`, `AudioTrackRequest` and `SubtitlesRequest`, and `mediad.playback.player.SeekRequest` and `VolumeRequest` (shared with the [extension methods](../extensions/api-reference.md#calls-of-the-extension)), are the bodies of the `POST /player/...` routes, `KeyRequest` the one of `POST /remote/key`.
- `mediad.api.mdns.ZeroconfRegistrar`: mDNS registration; `Registrar` is the protocol it implements.
- `mediad/__main__.py`: reads the settings, sets up the log, builds the app and runs uvicorn
  (`python -m mediad`).
