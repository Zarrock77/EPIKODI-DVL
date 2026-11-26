# Desktop app: library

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

## The player

Enter on an item plays it full screen. The player has pages of its own:
[playback](playback.md) (how a media is played, formats, the end and the errors), the
[player overlay](player-overlay.md) (the controls and their automatic hiding) and the
[player channel](player-channel.md) (what the daemon is told).
