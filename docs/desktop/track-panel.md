# Desktop app: subtitles and audio panel

Part of the [desktop app documentation](README.md).

The panel the player opens to choose the audio track (`lib/track_panel.dart`), screen T15 of the
[interface specification](../design/ui-spec.md#7-screens). User story #122, task #374. The subtitles
come in the same panel with #376.

## Opening and closing

- « Subtitles and audio », at the right of the control row of the
  [player overlay](player-overlay.md#layout), opens it. So does the Menu key anywhere in the overlay:
  from a hidden overlay that is 2 key presses, the first one showing the overlay (ui-spec 10,
  « Media »).
- It is a dialog over the player (`showTrackPanel`), so the video keeps playing under it. The focus
  starts on the track that plays, else on the first one. Back closes it and the focus goes back to
  the control that opened it.
- While it is open, the overlay does not hide by itself: `AutoHideOverlay` only starts its timer while
  its page is the top route, since hiding would move the focus out of the panel. The delay starts
  again once the panel closes.
- The phone's commands still apply while it is open (pause, seek, a track), and the panel follows a
  track changed from the phone. A media that ends, or a stop from the phone, closes the panel and
  leaves the player.

## What it lists

- Under the « Audio » section title, one row per audio track of the media, without libmpv's `auto`
  and `no` entries: its language, its title and its channels joined with « · »
  (« French · Commentary · 5.1 »).
- The language is named from the ISO 639 code of the file (`eng`, `fre`, `fr`, `pt-BR`), for the
  common languages; any other code is written as it is. With no language, the row says « Track 2 ».
- The channels: « Mono », « Stereo », « 5.1 », « 7.1 », else « 3 channels ».
- The title is left out when it adds nothing: when it is the language again, or when it only says
  « audio description », which the mark says.
- A media with no audio track says so.

## Audio description

A track is marked « Audio description » when:

- the file flags it: libmpv reads the flag (`visual-impaired` in its `track-list`) but `media_kit` does
  not pass it on, so `PlayerPage` reads `track-list/N/type`, `track-list/N/visual-impaired` and
  `track-list/N/id` through `NativePlayer.getProperty` each time the track list changes;
- or its title says so: « Audio description », « Audiodescription », « Described video »,
  « Descriptive audio », « visually impaired », or `AD` as a word in capitals.

## Choosing a track

Enter (or a click) on a row calls `Player.setAudioTrack`. The panel stays open. The track that plays
is the one libmpv reports (its `aid` property, observed by `PlayerPage`), so the check moves once
libmpv has switched, and also when libmpv chose the track by itself.

## Accessibility

- The track that plays has a check icon and the others keep its room, so it is not shown by colour
  alone.
- Each row is one button node named with its words and its place in the list (« French, Commentary,
  5.1, 2 of 3 »), with the `selected` state.
- A choice is announced politely: « Audio: English, Stereo, Audio description ».
- The title of the panel names the dialog and is read first. The focus is the ring of ui-spec 6.1.

## Tests

`test/track_panel_test.dart` checks the words (languages, channels, titles that say audio
description), the rows with and without an audio description track, the check and the `selected`
state, the first focus, the choice and its announcement, a track list that changes while the panel is
open, and Back. `test/auto_hide_overlay_test.dart` checks the Menu key from a hidden overlay, an
overlay that stays under the panel, and the focus back on Play/Pause.

Limits are in [known-limits.md](known-limits.md).
