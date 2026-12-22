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
The connection itself is `DaemonChannel` (`lib/daemon_channel.dart`), shared with the
[events of the daemon](daemon-connection.md#what-changes-on-the-daemon-libevent_linkdart).

## Commands

`commands` is a broadcast stream of `PlayCommand(url, title)`, which `SalonApp` turns into a player
page ([playback.md](playback.md#starting-a-playback)). `playback` is a broadcast stream of
`PlaybackCommand`, a sealed class: `PauseCommand` (`pause` and `resume`), `StopCommand`,
`SeekCommand(position)`, `VolumeCommand(level, muted)`, `AudioTrackCommand(id)` and
`SubtitlesCommand(id)` (`null`: off). A malformed one (a negative position, a level above 100, an id
that is not text, a `subtitles` with no `id`) is dropped. They apply as follows:

- **The volume** is the app's, not the media's: `SalonApp` sets `PlayerVolume` (`set(level, muted:)`),
  whether a media plays or not, which reports it back to the daemon like any change.
- **The others** go to the `PlayerPage` still on the navigator, also under the
  [track panel](track-panel.md) (a page that a play command replaced is closing and ignores them),
  through `PlayerCommands` (`lib/player_commands.dart`): `pause` and `resume` on the
  player, `stop` leaves the page as its « Leave playback » button does (the track panel closed first), `seek` goes to the position, and a
  track command picks the track libmpv lists with that id (`SubtitleTrack.no()` for `null`). An id
  libmpv does not list, or its own `auto` and `no`, is ignored.
- **Each one is announced** to the screen reader with the words of the same action made with the
  keyboard, since no key was pressed on the TV: « Paused », « Playing », the time reached (« 1:15 »),
  « Volume 40 % », « Muted », « Sound on, volume 40 % », « Audio track English », « Subtitles off ». A track
  is named by its title, else its language, else its id. `stop` says nothing: the focus goes back to
  the screen below, which the screen reader reads.

`keys` is a broadcast stream of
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
- `PlaybackSession.reportTracks(tracks)` sends `tracks` (a `MediaTracks`: the audio and subtitle
  `MediaTrack`s with their id, language and title, and the selected ids) when it differs from the
  last one sent.
- `reportVolume(level, muted)` sends `volume` when the level (0 to 100) or the mute changes.
  `SalonApp` calls it at start and on every change of `PlayerVolume`, since the daemon keeps the
  volume even when nothing plays.
- Every message is dropped while disconnected, but the link keeps the state. On each connection it
  sends it again: `volume`, then the media that plays (`started` with the duration known, then
  `position`, or `paused` when it is paused, then its `tracks`).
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
- The tracks: the page calls the monitor when libmpv's track list changes (`player.stream.tracks`)
  and when the selected tracks change. The selection is read from libmpv itself, its `aid` and `sid`
  properties (`NativePlayer.observeProperty`): media_kit's own selection stays `auto` until a track is
  set through it, while libmpv has chosen one. The report lists the media's tracks, without libmpv's
  `auto` and `no` entries, cut to what the daemon accepts (100 tracks, an id of 64 characters, a
  language of 32, a title of 200). Before the media plays they are kept, and sent just after
  `started`.
- Once the page closed, the monitor reports nothing more.

The page keeps what needs it: the player, the commands applied to it (through `PlayerCommands`), the
error view, and the return to the library at the end of a media.

Tests: `test/player_link_test.dart` and `test/playback_monitor_test.dart`, against a real WebSocket
server on the loopback interface; `test/player_commands_test.dart`, with a fake of media_kit's
`Player`; the volume in `test/salon_app_test.dart` ([run-and-test.md](run-and-test.md)).
