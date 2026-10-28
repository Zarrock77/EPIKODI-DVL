# Daemon: player channel

Part of the [daemon documentation](README.md).

All messages are JSON text frames with a `type` field. The connection itself is the registration:
there is no hello message; the handshake needs the local token (see [authentication.md](authentication.md)).

| Direction | Message | Meaning |
|---|---|---|
| daemon to player | `{"type": "play", "url": "...", "title": "..."}` | Open this media full screen. `url` is an http URL or a file path the player can open; a new `play` replaces the video that is playing. |
| daemon to player | `{"type": "pause"}`, `{"type": "resume"}` | Pause or resume the video that is playing. Ignored when nothing plays. The next `position` report carries the new `playing` flag. |
| player to daemon | `{"type": "position", "position_ms": 12000, "duration_ms": 90000, "playing": true}` | Where the player is. Sent when the second or the `playing` flag changes (about once per second), and again after a reconnection. `duration_ms` is `0` until known. |

The daemon ignores a message that is not JSON or does not match this shape (wrong `type`, negative
value) and keeps the connection. The desktop app does the same with commands it does not know.
The `position` report of a player that was replaced by a newer one is ignored. Later commands from
the ADR (`seek`, `volume`, tracks) are not defined yet.

Python entry points:

- `mediad.api.app.create_app(local_token, ...)`: builds the application and opens its database
  (in memory unless `db_path` is given). The local token is required (and must not be empty). Other
  parameters let tests inject a TMDB token, HTTP transports for WebDAV and TMDB, a registrar and a
  clock (for the code expiry).
- `mediad.api.app.create_app_from_settings(settings)`: used in production, from the
  [settings](configuration.md) read by `mediad.config.load()`.
- `mediad.library.webdav.list_dir()` and `walk()`: WebDAV listing and recursive walk.
- `mediad.library.recognize.recognize()`, `is_video()`: file name recognition.
- `mediad.library.tmdb.lookup()`: TMDB search; raises `TmdbUnavailable` on failure.
- `mediad.playback.player.PlayerChannel`: the registered player, the commands sent to it and its
  last `PositionReport`. `mediad.api.app.PlayRequest` is the body of `POST /player/play`.
- `mediad.api.mdns.ZeroconfRegistrar`: mDNS registration; `Registrar` is the protocol it implements.
- `mediad/__main__.py`: reads the settings, sets up the log, builds the app and runs uvicorn
  (`python -m mediad`).
