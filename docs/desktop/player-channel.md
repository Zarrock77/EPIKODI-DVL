# Desktop app: player channel

Part of the [desktop app documentation](README.md).

The desktop side of `/ws/player` (`lib/player_link.dart`): the app registers there as the player,
receives the commands of the daemon and reports what it plays. The messages are defined by the
daemon, in [its player channel page](../daemon/player-channel.md); what the daemon does with the
reports (the state of `GET /player`, the events for the phone) is described there too.

## Connection

`PlayerLink(baseUrl, {token, retryDelay})` turns `http(s)://host:port` into
`ws(s)://host:port/ws/player`, connects with `dart:io` `WebSocket` (no extra dependency) and
reconnects every `retryDelay` (2 s) when the connection is refused or lost, until `close()`. The
daemon may therefore start after the app or restart. The handshake carries
`Authorization: Bearer <token>`; a refused handshake (no or wrong token) is retried like any other
failure and nothing is shown to the user. `token` is read at each connection: `main()` sets it once
the daemon answers and after each restart ([daemon-connection.md](daemon-connection.md#after-a-crash)).

## Commands

`commands` is a broadcast stream of `PlayCommand(url, title)`, which `SalonApp` turns into a player
page ([playback.md](playback.md#starting-a-playback)); `pauses` is a broadcast stream of `true`
(`pause`) and `false` (`resume`), applied by the open `PlayerPage`; `keys` is a broadcast stream of
`RemoteKey` (`up`, `down`, `left`, `right`, `ok`, `back`, `home`, `playPause`), the keys of a phone's
remote, which the app handles as its keyboard keys
([keyboard-navigation.md](keyboard-navigation.md#the-remote-of-a-phone)). Anything else the daemon
sends (not JSON, unknown `type` or key, wrong field types) is ignored.

## Reports

- `started(media, duration:)` sends `started` and returns a `PlaybackSession`, through which the rest
  of that media is reported:
  - `report(position, duration, playing)`, called on every change of the player: `paused` or
    `resumed` (with the position) when `playing` changes, otherwise `position` when the whole second
    changes, so about once per second while it plays and after a seek;
  - `reportError(code, detail)`: `error`, the detail cut to the 500 characters the daemon accepts;
  - `stop(reason, position)`: `stopped` with the reason (`StopReason.stopped`, `ended`, `error`) and
    the exact position, the resume point. A session that stopped sends nothing more.

  A newer `started` replaces the session. It first reports the old one as stopped by the user, at
  its last known position: a play command pushes the new page before the old one is closed, so the
  old page's own stop would come too late. The reports of the old session are then dropped, so a page
  that is still closing (its player plays during the route transition) cannot overwrite the new
  media.
- `NowPlaying` is what `started` says: `mediaId` (null for a play command, and for now for library
  items too, see [known-limits.md](known-limits.md)), `title` and `kind` (`movie`, `episode` or
  `unknown` from the library, `video` for a play command).
- `reportVolume(level, muted)` sends `volume` when the level (0 to 100) or the mute changes.
  `SalonApp` calls it at start and on every change of `PlayerVolume`, since the daemon keeps the
  volume even when nothing plays.
- Every message is dropped while disconnected, but the link keeps the state. On each connection it
  sends it again: `volume`, then the media that plays (`started` with the duration known, then
  `position`, or `paused` when it is paused).
- `close()` reports a media that still plays as stopped by the user at its last known position, then
  closes the connection.

## What the player page reports

`PlayerPage` passes every change of the player streams, and its errors, to a `PlaybackMonitor`
(`lib/playback_monitor.dart`), which makes the calls, whether the playback came from the library or
from a command. The page gives it the player's state and how to stop it, so the monitor runs without
libmpv in the tests:

- `started` waits for the player to play: libmpv opens a media paused, and reporting at once would
  send a false `paused` at the start. Its duration is often still `0` then; the `position` reports
  carry it once known.
- The end of the media (`completed`) gives `stopped` with the reason `ended`. Closing the page gives
  `stopped` with the reason `stopped` and the exact position; it is ignored when the media ended or
  another one started (that `started` already stopped it).
- A media that cannot be opened gives `error`, then `stopped` with the reason `error`
  ([playback.md](playback.md#when-a-media-cannot-be-played)); leaving while its cause is being looked
  for gives that `stopped` alone, and the cause found afterwards is dropped.
- Once the page closed, the monitor reports nothing more.

The page keeps what needs it: the player, the pause and resume commands applied to it, the error
view, and the return to the library at the end of a media.

Tests: `test/player_link_test.dart` and `test/playback_monitor_test.dart`, against a real WebSocket
server on the loopback interface ([run-and-test.md](run-and-test.md)).
