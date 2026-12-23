# Desktop app: playback

Part of the [desktop app documentation](README.md).

How a media is played: where a playback comes from, how libmpv gets the file, which formats, the end
of a media and the errors. The controls over the video are in [player-overlay.md](player-overlay.md),
what the daemon is told in [player-channel.md](player-channel.md).

## Starting a playback

- From the library: Enter on a movie pushes `PlayerPage` with its title, the kind `movie` and its
  library media id (`NowPlaying`), and its stream URL ([library-and-player.md](library-and-player.md)).
  Enter on an episode of a series page does the same with the kind `episode` and a title such as
  « Demo Show · S1 E2 · The title » ([series-page.md](series-page.md)).
- From the home screen: Enter on « Continue watching » does the same once « Resume » is chosen, with
  the resume point the daemon saved as `PlayerPage.start` ([resume-choice.md](resume-choice.md)).
  `PlayerPage` gives it to `Media(url, start:)`, libmpv's own `start` option: the file opens there,
  with no seek once it plays. A movie page and an episode with a resume point offer the same choice;
  every other playback starts from the beginning.
- From the daemon: a `play` command (sent by the phone through `POST /player/play`) makes `SalonApp`
  go back to the app shell (`popUntil` the first route) and push a `PlayerPage` for it, so a new
  command replaces the video that is playing. Such a media has no library id and the kind `video`.

`PlayerPage` (`lib/player_page.dart`) owns the `Player` and its `VideoController`, opens the URL in
`initState`, and disposes the player with the page. It draws the video with `NoVideoControls`, so the
only controls are the overlay, and applies the volume of `PlayerVolumeScope` (0 when muted).
libmpv (`media_kit`) does all the playback; there is no other player.

## Through the daemon

Each catalogue item carries its `stream_url`, a route of the daemon
(`/sources/<id>/stream?path=<path>`, the path percent-encoded) that the client makes absolute. To
play a movie the app opens `PlayerPage` with it and `client.authHeaders` (`Authorization: Bearer
<local token>`), which `PlayerPage` gives to `Media(url, httpHeaders:)`. libmpv therefore talks to the daemon only; the WebDAV address and
credentials never leave it ([streaming](../daemon/streaming.md)).

A play command may carry any URL, so `headersFor(client, url)` in `main.dart` adds the token only
when the URL has the same scheme, host and port as `client.baseUrl` (parsed `Uri` comparison); any
other URL, or a file path, is opened without headers.

## Certificates

An https video (added by an extension, or sent by a play command) plays only if its certificate is
valid. libmpv checks none by default, and the one of `media_kit` knows no authority, so the player
sets `tls-verify` and gives it the authorities trusted by Mozilla, shipped as an asset
(`apps/desktop/assets/certificates/`, updated by hand from `certifi`). A refused certificate shows
the message of a website that does not answer. A server with a self-signed certificate is refused.

On Windows, libmpv opens that file with the code page of the process, so the app sets it to UTF-8 in
its manifest (`windows/runner/runner.exe.manifest`): a folder with an accent works from Windows 10
1903 on, not on older versions.

To check: copy the release bundle into a folder such as `Hélène` and play an https video.

## Formats

- The library lists the files whose extension is `.mkv`, `.mp4`, `.webm`, `.avi`, `.m4v` or `.mov`
  (the daemon's [recognition](../daemon/recognition.md)).
- The player plays whatever libmpv can open: nothing in the app depends on the container or the
  codec. libmpv chooses the decoder: the GPU when it can (`d3d11va-copy` on Windows), software
  otherwise.
- Checked: MP4 (H.264, AAC), MKV (H.264, AAC, two audio and eight subtitle tracks) and WebM (VP8,
  Opus), through the stream route on Windows: start, seeks, pause, end, sound
  ([format-checks.md](format-checks.md)); 4K under the overlay ([playback-measurements.md](playback-measurements.md));
  seeking over the stream route ([seek-measurements.md](seek-measurements.md)). Not yet on Linux.
- Audio and subtitle tracks: libmpv plays the default ones; choosing them is #122.

## The end of a media

When libmpv reaches the end (`completed`), the page reports `stopped` with the reason `ended` and goes
back to the screen it was started from, unless it is already leaving (a play command replaced it).

## When a media cannot be played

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
| VP8 video (WebM), which plays | « Could not open codec. » once the file is open (tracks listed), while libmpv tries the hardware decoders; then it plays in software ([format-checks.md](format-checks.md)) |
| WebM with no `Duration` element (as a browser records it), which plays | The same, with the duration still zero (libmpv estimates one later) |
| No usable sound device, the media plays | « Could not open/initialize audio device -> no sound. » once the file is open (tracks listed), then it plays without sound |

In every failing case the player still says it is playing and buffering, and neither the tracks nor
the duration ever come, so the page relies on the error and on those two (the decisions are in
`PlaybackMonitor`, `lib/playback_monitor.dart`, see [player-channel.md](player-channel.md#what-the-player-page-reports)):

- An error that comes **before libmpv opened the media** (no track listed and the duration still
  zero, `cannotOpen` in `lib/playback_failure.dart`) means it cannot be opened. libmpv lists the
  tracks as soon as its demuxer opened the file, before any decoder or the sound device starts, so
  every error it recovers from comes after them. The page stops the player, then
  `diagnosePlaybackFailure` finds the cause: a file path is looked up on the disk (missing, or there
  but unplayable); an http URL is asked again for one byte with the same headers, and its status
  gives the cause (`401`/`403`, `404`, `502`/`503`/`504`, a success meaning the file itself cannot be
  played, no connection within 5 s or no answer within 15 s, longer than the 10 s the daemon waits
  for a share before its `502`). A URL that names no server (`http://`, from a play command) is not
  a valid address.
- The cause is a `PlaybackFailure`: a title, what to do, and the `code` reported to the daemon
  (`unsupported_format`, `not_found`, `unauthorized`, `source_unreachable`, `unreachable`, `failed`,
  `invalid_url`, `site_unreachable`, `site_refused`; the daemon's own codes where one matches). An
  https URL with no headers is a video on a website (added by an extension): no connection gives
  `site_unreachable`, which says to check the internet connection, and `401`/`403`/`404`/`410` give
  `site_refused` (removed or moved); any other error is `failed`. The page reports `error` (that code, and
  libmpv's text as the detail) and `stopped` with the reason `error`.
- `PlaybackErrorView` then replaces the overlay (ui-spec 6.13, E05, on the alert pattern of E03): a
  box with the error edge, the alert icon and the title in the error colour, what happened and what
  to do, and « Back to the library », which has the focus. The message is announced at once
  (assertive). Back, like the button, leaves the player.
- Errors once the media is open are not shown: libmpv gives up a decoder for another (VP8 on
  Windows), plays without sound when no sound device works, plays through a damaged frame, and a
  stream that breaks reaches the end of the media.

Limits are in [known-limits.md](known-limits.md); tests and hand checks in
[run-and-test.md](run-and-test.md).
