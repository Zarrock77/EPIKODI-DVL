# Desktop app: library and player

Part of the [desktop app documentation](README.md).

## Library screen (`lib/home_page.dart`)

The library is the Movies section of the [app shell](app-shell.md) until the movie and series grids
replace it (#115).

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
- `PlayerOverlay` is stateless and holds the layout: back button and title at the top; play/pause,
  elapsed time, seek bar and total duration at the bottom. The overlay is shown all the time.
- The seek bar is disabled while the duration is unknown (zero).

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
