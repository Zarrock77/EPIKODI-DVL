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
- `report(position, duration, playing)` sends `{"type": "position", "position_ms", "duration_ms", "playing"}`
  only when the whole second or the `playing` flag differs from the last report, and drops it while
  disconnected. After a reconnection the next call is always sent.
- Playback started from the library (Enter on an item) uses the same link as a page opened by a
  daemon command: it reports its position and obeys `pause` and `resume`.
