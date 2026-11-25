# Desktop app: library and player

Part of the [desktop app documentation](README.md).

## Library screen (`lib/home_page.dart`)

- `_Library` shows the notices first (folders that could not be read, TMDB unavailable, no TMDB
  token), each with an icon and text.
- `_MediaTile` is one row per item. The first item is focused at start. Focusing a row selects it and
  scrolls it into view.
- `_Details` shows the poster (if any), the label, the rating, the overview (or "No description
  available.") and the file path.
- Three buttons at the top right (outlined, with the focus ring): "Sources" opens the
  [sources page](sources.md) (the library is scanned again on return), "Paired phones" opens
  `DevicesDialog`, "Pair a phone" opens `PairingDialog`.
- Every source is scanned, one after the other; the source of each item is kept to build the stream
  URL of the played item. A source whose scan fails is written out as a notice, the others are shown.

## Player (`lib/player_page.dart`)

- `PlayerPage` owns the `Player` and its `VideoController`, opens the URL in `initState` and disposes
  the player with the page.
- `PlayerOverlay` is stateless and holds the layout of the [interface specification](../design/ui-spec.md)
  (6.12, screen T14): the title at the top; at the bottom the seek bar with the elapsed time on the
  left and the remaining time on the right (`6:12`, `-8:36`), then the volume (mute, down, the level
  written « 80 % » or « Muted », up), back 10 seconds, play/pause, forward 10 seconds and « Leave
  playback ». A dark veil sits under the text at the top and at the bottom. The overlay is shown all
  the time (automatic hiding is #292).
- It is laid out on the 1920 × 1080 canvas and scaled to the screen height, so it is the same on a
  720p window and on a 4K screen (`shortcut:` until the whole app gets that scale, #174).
- The seek bar is our own widget, not a Flutter `Slider` (which moves by a tenth of the video per
  key): Left and Right move by 10 seconds, within the video, and a click goes to that point. It does
  nothing while the duration is unknown (zero), but can still be focused and read out.
- The volume goes from 0 to 100 by steps of 5. `PlayerVolume` keeps it, with the mute state, from one
  video to the next while the app runs: `SalonApp` holds one and gives it to every page through
  `PlayerVolumeScope`, and `PlayerPage` applies it to libmpv (`setVolume`, 0 when muted). Changing the
  level turns the sound back on. The mute button shows the state, as most players do (a speaker, or
  a crossed-out speaker when muted), while its name says the action (« Mute », « Sound on »).

## Playing through the daemon

`HomePage` keeps the id of the scanned source. To play an item it opens `PlayerPage` with
`client.streamUrl(sourceId, item.path)` (`<daemon>/sources/<id>/stream?path=<path>`) and
`client.authHeaders` (`Authorization: Bearer <local token>`), which `PlayerPage` gives to
`Media(url, httpHeaders:)`. libmpv therefore talks to the daemon only; the WebDAV address and
credentials never leave it. The old direct-WebDAV URL builder was removed.

A play command from the daemon (see below) may carry any URL, so `headersFor(client, url)` in
`main.dart` adds the token only when the URL has the same scheme, host and port as
`client.baseUrl` (parsed `Uri` comparison); any other URL is opened without headers.

## Player channel (`lib/player_link.dart`)

- `PlayerLink(baseUrl, {token, retryDelay})` turns `http(s)://host:port` into `ws(s)://host:port/ws/player`,
  connects with `dart:io` `WebSocket` (no extra dependency) and reconnects every `retryDelay`
  (2 s) when the connection is refused or lost, until `close()`. The daemon may therefore start
  after the app or restart. The handshake carries `Authorization: Bearer <token>`; a refused handshake
  (no or wrong token) is retried like any other failure and nothing is shown to the user. `token`
  is read at each connection: `main()` sets it once the daemon answers and after each restart
  ([daemon-connection.md](daemon-connection.md#after-a-crash)).
- `commands` is a broadcast stream of `PlayCommand(url, title)`; `pauses` is a broadcast stream of
  `true` (`pause`) and `false` (`resume`), applied by the open `PlayerPage`. Anything else the daemon sends (not
  JSON, unknown `type`, wrong field types) is ignored.
- The link reports playback with the messages of
  [the daemon's player channel](../daemon/player-channel.md). `started(media, duration:)` sends
  `started` and returns a `PlaybackSession`, through which the rest of that media is reported:
  - `report(position, duration, playing)`, called on every change of the player: `paused` or
    `resumed` (with the position) when `playing` changes, otherwise `position` when the whole second
    changes, so about once per second while it plays and after a seek;
  - `stop(reason, position)`: `stopped` with the reason (`StopReason.stopped`, `ended`, `error`) and
    the exact position, the resume point. A session that stopped sends nothing more.

  A newer `started` replaces the session: the reports of the old one are dropped, so a page that is
  still closing (its player plays during the route transition) cannot overwrite the new media.
- `reportVolume(level, muted)` sends `volume` when the level (0 to 100) or the mute changes.
  `SalonApp` calls it at start and on every change of `PlayerVolume`, since the daemon keeps the
  volume even when nothing plays.
- `NowPlaying` is what `started` says: `mediaId` (null for a play command, and for now for library
  items too, see [known-limits.md](known-limits.md)), `title` and `kind` (`movie`, `episode` or
  `unknown` from the library, `video` for a play command).
- Every message is dropped while disconnected, but the link keeps the state. On each connection it
  sends it again: `volume`, then the media that plays (`started` with the duration known, then
  `position`, or `paused` when it is paused).
- `close()` reports a media that still plays as stopped by the user at its last known position, then
  closes the connection.

`PlayerPage` makes the calls. Playback started from the library (Enter on an item) uses the same
link as a page opened by a daemon command, and both obey `pause` and `resume`:

- `started` waits for the player to play: libmpv opens a media paused, and reporting at once would
  send a false `paused` at the start. Its duration is often still `0` then; the `position` reports
  carry it once known.
- The end of the media (`completed`) gives `stopped` with the reason `ended`. Closing the page gives
  `stopped` with the reason `stopped` and the exact position; it is ignored when the media ended or
  another one started.
