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
  playback ». A dark veil sits under the text at the top and at the bottom.
- `AutoHideOverlay` (ui-spec 6.12) shows the overlay and hides it 5 s after the last key or mouse
  move, only while the video plays. It never hides by itself while the video is paused or loading
  (libmpv `buffering`), nor when a screen reader is on or animations are turned off (ui-spec 10,
  « Time »). It comes back when the video pauses (a pause sent from the phone, say). It fades in
  150 ms, at once when animations are turned off.
  - Hidden, its controls can be neither focused nor clicked: a node of its own holds the focus, so the
    first key only shows the overlay (keys in [keyboard-navigation.md](keyboard-navigation.md#keys)), and
    a click or a mouse move only shows it. Each time it shows, Play/Pause gets the focus (`playFocus`).
  - Every key restarts the delay, also the ones a control takes itself (the seek bar takes Left and
    Right): a global `HardwareKeyboard` handler sees them all and lets them through.
  - Back: while it is shown, `AutoHideOverlay` gives `BackIntent` an action that hides it; hidden, it
    gives none, so Back goes on to `FocusNavigation`, which leaves the player.
  - A screen reader: only Android and iOS report one (`accessibleNavigation`), and only Linux reports
    the animation setting (`disableAnimations`, from GNOME). On Windows and Linux, Flutter turns its
    semantics on when an assistive technology first asks for them, so `semanticsEnabled` counts as a
    screen reader too (measured off on Windows with no screen reader running).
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
- The overlay and the error view share one scale helper (`_OnCanvas`).

## Playback errors and the end of a media

libmpv only reports its errors as log lines (media_kit's `error` stream), and they do not say why:
a `401` and a `404` from the stream route both read « Failed to open http://… ». What it reports was
measured on Windows for each case:

| Case | What libmpv reports |
|---|---|
| Text file renamed `.mkv`, empty file | « Failed to recognize file format. » at once |
| Missing file | « Cannot open file '…' », then « Failed to open … », at once |
| `404` or `401` from the stream route | « Failed to open http://… » at once |
| Share out of reach (the daemon answers `502`) | « Failed to open http://… » after about 2 s |
| Server that refuses the connection | « tcp: Connection to … failed », after about 5 s |
| Truncated file | No error: it plays what it has, then reaches the end |
| VP8 video (WebM), which plays | « Could not open codec. » once the file is open (duration known), while libmpv tries the hardware decoders; then it plays in software ([format-checks.md](format-checks.md)) |

In every failing case the player still says it is playing and buffering, and the duration stays
unknown, so `PlayerPage` relies on the error and on the duration:

- An error that comes **before libmpv opened the media** (duration still zero, `cannotOpen`) means it
  cannot be opened. The page stops the player, then `diagnosePlaybackFailure` (`lib/playback_failure.dart`) finds the
  cause: a file path is looked up on the disk (missing, or there but unplayable); an http URL is asked
  again for one byte with the same headers, and its status gives the cause (`401`/`403`, `404`,
  `502`/`503`/`504`, a success meaning the file itself cannot be played, no answer within 5 s).
- The cause is a `PlaybackFailure`: a title, what to do, and the `code` reported to the daemon
  (`unsupported_format`, `not_found`, `unauthorized`, `source_unreachable`, `unreachable`, `failed`;
  the daemon's own codes where one matches). The page reports `error` (that code, and libmpv's text as
  the detail) and `stopped` with the reason `error`.
- `PlaybackErrorView` then replaces the overlay (ui-spec 6.13, E05, on the alert pattern of E03): a
  box with the error edge, the alert icon and the title in the error colour, what happened and what
  to do, and « Back to the library », which has the focus. The message is announced at once
  (assertive). Back, like the button, leaves the player.
- Errors once the media is open are not shown: libmpv gives up a decoder for another (VP8 on
  Windows), plays through a damaged frame, and a stream that breaks reaches the end of the media.

When the media ends (`completed`), the page reports `stopped` with the reason `ended` and goes back
to the screen it was started from, unless it is already leaving (a play command replaced it).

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
  - `reportError(code, detail)`: `error`, the detail cut to the 500 characters the daemon accepts;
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
  another one started. A media that cannot be opened gives `error`, then `stopped` with the reason
  `error` ([above](#playback-errors-and-the-end-of-a-media)); leaving while its cause is being looked
  for gives that `stopped` alone.
