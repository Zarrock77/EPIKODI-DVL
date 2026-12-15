# Desktop app: subtitles and audio panel

Part of the [desktop app documentation](README.md).

The panel the player opens to choose the subtitles and the audio track (`lib/track_panel.dart`),
screen T15 of the [interface specification](../design/ui-spec.md#7-screens). User story #122, tasks
#374 (audio), #376 (subtitles) and #377 (subtitle delay). How the subtitles are drawn over the video is in
[player-overlay.md](player-overlay.md#subtitles).

## Opening and closing

- « Subtitles and audio », at the right of the control row of the
  [player overlay](player-overlay.md#layout), opens it. So does the Menu key anywhere in the overlay:
  from a hidden overlay that is 2 key presses, the first one showing the overlay (ui-spec 10,
  « Media »).
- It is a dialog over the player (`showTrackPanel`), so the video keeps playing under it. It has two
  columns, « Subtitles » then « Audio », read in that order; Left and Right go from one to the other.
  The focus starts on the subtitles shown, « Off » when there are none. Back closes it and the focus
  goes back to the control that opened it.
- While it is open, the overlay does not hide by itself: `AutoHideOverlay` only starts its timer while
  its page is the top route, since hiding would move the focus out of the panel. The delay starts
  again once the panel closes.
- The phone's commands still apply while it is open (pause, seek, a track), and the panel follows a
  track changed from the phone. A media that ends, or a stop from the phone, closes the panel and
  leaves the player.

## Subtitles

The column lists, in this order:

1. « Off »;
2. the subtitle tracks inside the media (`Player.state.tracks.subtitle`, without libmpv's `auto` and
   `no`): their language, and their title when it is not the language again (« English · Signs »);
   with no language, « Track 2 »;
3. the subtitle files next to the video, from the daemon (`GET /media/{id}/subtitles`, #375): their
   language (else their file name), then « Forced » and « Hearing impaired » when their name says so
   (« French · Forced »). « External file » follows the language only when a track inside the media
   would read the same (« French » and « French · External file »): it tells the two apart, and
   otherwise it is a second of speech on every row for nothing (#452).

How a choice is applied (`SubtitleLoader`, `lib/subtitle_loader.dart`), one after the other:

- « Off »: `SubtitleTrack.no()`; a track of the media: `setSubtitleTrack` with it.
- A file is loaded the first time it is chosen, with `SubtitleTrack.uri(url, title:, language:)`
  (libmpv's `sub-add`, which selects it). The track that comes from its URL (`external-filename` in
  libmpv's `track-list`) gives its id, kept by file id: a file chosen again, even while it loads, is
  selected by that id, never added twice, and it is not listed among the tracks of the media.
- A file that cannot be loaded (deleted or renamed since the index, share unreachable) has no such
  track. `media_kit` does not report the failure and libmpv keeps the subtitles it showed, so the check
  stays on them; the row of the file says « Could not be loaded ». Choosing it again tries again.
- The URL of a file is the daemon's stream route, made absolute against the daemon address by the
  client, like the URL of the video. libmpv sends a file the HTTP headers of the media it plays, so the
  token reaches the daemon only, as for the video (`headersFor` in `main.dart`).
- Only the library media have files: `AppShell` gives `PlayerPage` a loader for its media id. A video
  sent by a play command from the phone has its own tracks only. When the daemon cannot list the files,
  the panel offers the tracks of the media.
- What is shown is libmpv's `sid` (observed by `PlayerPage`), so the check follows a choice made from
  the phone too.

## Audio

- One row per audio track of the media, without libmpv's `auto` and `no` entries: its language, its
  title and its channels joined with « · » (« French · Commentary · 5.1 »).
- The language is named from the ISO 639 code of the file (`eng`, `fre`, `fr`, `pt-BR`), for the
  common languages; any other code is written as it is. With no language, the row says « Track 2 ».
  The same names serve the subtitles.
- The channels: « Mono », « Stereo », « 5.1 », « 7.1 », else « 3 channels ».
- The title is left out when it adds nothing: when it is the language again, or when it only says
  « audio description », which the mark says.
- A media with no audio track says so.
- Enter (or a click) calls `Player.setAudioTrack`. The track that plays is the one libmpv reports (its
  `aid` property, observed by `PlayerPage`), so the check moves once libmpv has switched, and also
  when libmpv chose the track by itself.

### Audio description

A track is marked « Audio description » when:

- the file flags it: libmpv reads the flag (`visual-impaired` in its `track-list`) but `media_kit` does
  not pass it on, so `PlayerPage` reads `track-list/N/type`, `track-list/N/visual-impaired` and
  `track-list/N/id` through `NativePlayer.getProperty` each time the track list changes;
- or its title says so: « Audio description », « Audiodescription », « Described video »,
  « Descriptive audio », « visually impaired », or `AD` as a word in capitals.

## Subtitle delay

Below the two columns, « Subtitle delay » holds one row, « For this video », with a value picker
(ui-spec 6.8, `ValuePicker`): Left and Right move the delay by 0.1 s, from -5 s to +5 s; a positive
delay shows the subtitles later. Down from either column reaches it, Up goes back.

- The video starts with the delay of the profile ([settings](settings.md#subtitles)). A change here
  is for the video that plays only: the right delay depends on the file, so it is not saved, and the
  next video starts again from the profile's delay (decided by the product owner on 2026-12-05).
- `PlayerPage` gives it to libmpv (`sub-delay`, in seconds, through `NativePlayer.setProperty`);
  libmpv then shifts the text that `Player.stream.subtitle` gives, so `PlayerSubtitles` follows.
- It is one adjustable node named « Subtitle delay, For this video », its value spoken in words
  (« 0.3 seconds later »); a change is announced « Subtitle delay: 0.3 seconds later ».

## Accessibility

- What plays has a check icon and the other rows keep its room, so it is not shown by colour alone.
- Each row is one button node named with its words and its place in its column (« French,
  Commentary, 5.1, 2 of 3 », « Off, 1 of 4 »), with the `selected` state.
- A choice is announced politely: « Subtitles: English », « Subtitles off »,
  « Audio: English, Stereo, Audio description ». The panel stays open. Subtitles are announced once
  they are applied; a file that failed says « Subtitles could not be loaded: English »,
  and its row keeps « Could not be loaded » in its text and its name.
- The title of the panel names the dialog and is read first; each column has a section title. The
  focus is the ring of ui-spec 6.1, and the colours and text styles are those of the current theme
  ([default theme](default-theme.md)).

## Tests

`test/subtitle_loader_test.dart` checks the choices against a fake libmpv: a file loaded once, one that
cannot be loaded then is, one chosen twice while it loads, a player that closes meanwhile.
`test/track_panel_test.dart` checks the words (languages, channels, titles that say audio
description, embedded subtitles, files and their flags), which subtitles are shown, the order of the
subtitles column, the checks and the `selected` state, the first focus, the choices and their
announcements, a file that cannot be loaded, Right from the subtitles to the audio, tracks that change
while the panel is open, the subtitle delay (its semantics, Down to it, Left and Right announced, the
end at +5 s), and Back. `test/auto_hide_overlay_test.dart` checks the Menu key from a hidden overlay,
an overlay that stays under the panel, and the focus back on Play/Pause. `test/daemon_client_test.dart`
checks the list of files with its absolute URLs.

Limits are in [known-limits.md](known-limits.md).
