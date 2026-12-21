# Desktop app: player overlay

Part of the [desktop app documentation](README.md).

The controls over the video (`lib/player_page.dart`), following the player screen of the
[interface specification](../design/ui-spec.md) (6.12, screen T14). Its keys are in
[keyboard-navigation.md](keyboard-navigation.md#keys), its screen reader support in
[accessibility.md](accessibility.md), the panel of « Subtitles and audio » in
[track-panel.md](track-panel.md).

## Layout

- `PlayerOverlay` is stateless, so it is tested without libmpv. At the top left, « Leave playback »
  then the title. At the bottom, the seek bar with the elapsed time on the left and the remaining time
  on the right (`6:12`, `-8:36`), then one row as in most players: back 10 seconds, play/pause,
  forward 10 seconds, the volume (mute, down, the level written « 80 % » or « Muted », up), and
  « Subtitles and audio » at the right, which opens the [track panel](track-panel.md). A dark veil
  sits under the text at the top and at the bottom. Play/Pause has the focus at start.
- The product owner chose this layout on 2026-12-02: ui-spec 6.12 had « Subtitles and audio » at the
  left and « Leave playback » at the right of the bottom row, with no place for the volume, and the
  three did not fit in one row.
- It is laid out on the 1920 × 1080 canvas, which the app scales to the screen height
  ([default-theme.md](default-theme.md#scale)), so it is the same on a 720p window and on a 4K
  screen, like the error view of [playback.md](playback.md#when-a-media-cannot-be-played).
- Colours are the player roles of the theme: text and icons `playerText`, round buttons
  `playerControl`, the track of the seek bar `playerTrack` with an `accent` fill; Play/Pause is
  `accent` with `onAccent`, « Leave playback » and « Subtitles and audio » `surface2` with `text`. The veils are the black
  `PictureShades` of the design tokens ([default theme](default-theme.md#colour-roles)).
- The focus is drawn in `playerText`, at the width of the theme's ring: a stroke on the edge of a
  button, and around the seek bar a ring at the theme's gap.

## Seek bar

Our own widget, not a Flutter `Slider` (which moves by a tenth of the video per key): Left and Right
move by 10 seconds (`seekStep`), within the video, and a click goes to that point. It does nothing
while the duration is unknown (zero), but can still be focused and read out. A screen reader gets a
slider whose value is « 6:12 of 14:48 ».

## Volume

From 0 to 100 by steps of 5. `PlayerVolume` keeps it, with the mute state, from one video to the next
while the app runs: `SalonApp` holds one and gives it to every page through `PlayerVolumeScope`, and
`PlayerPage` applies it to libmpv (`setVolume`, 0 when muted). Changing the level turns the sound
back on. The mute button shows the state, as most players do (a speaker, or a crossed-out speaker
when muted), while its name says the action (« Mute », « Sound on »). `SalonApp` also reports the
volume to the daemon ([player-channel.md](player-channel.md#reports)).

## Automatic hiding

`AutoHideOverlay` shows the overlay and hides it 5 s after the last key or mouse move, only while the
video plays. It never hides by itself while the video is paused or loading (libmpv `buffering`), nor
when a screen reader is on or animations are turned off (ui-spec 10, « Time »). It comes back when
the video pauses (a pause sent from the phone, say). It fades in 150 ms, at once when animations are
turned off, by « Reduce animations » ([settings.md](settings.md#reduce-animations)) or by the system.

- Hidden, its controls can be neither focused nor clicked: a node of its own holds the focus, so the
  first key only shows the overlay, and a click or a mouse move only shows it. The Play/Pause key
  also plays or pauses. Each time it shows, Play/Pause gets the focus (`playFocus`). Only hiding
  gives that node the focus: the arrows and Tab skip it (`skipTraversal`), so while the overlay is
  shown they cannot move the focus to it, where nothing would show it.
- Every key restarts the delay, also the ones a control takes itself (the seek bar takes Left and
  Right): a global `HardwareKeyboard` handler sees them all and lets them through.
- Back: while it is shown, `AutoHideOverlay` gives `BackIntent` an action that hides it; hidden, it
  gives none, so Back goes on to `FocusNavigation`, which leaves the player.
- It never hides while a panel is open above the player (the [track panel](track-panel.md)): its
  timer only runs while its page is the top route (`ModalRoute.isCurrentOf`), and starts again when
  the panel closes.
- A screen reader: only Android and iOS report one (`accessibleNavigation`), and only Linux reports
  the animation setting (`disableAnimations`, from GNOME). On Windows and Linux, Flutter turns its
  semantics on when an assistive technology first asks for them, so `semanticsEnabled` counts as a
  screen reader too (measured off on Windows with no screen reader running). The built-in speech
  turns them on as well: while it is on, only Back hides the overlay.
- Hidden, from the start of the fade, its controls are not read either: only « Player controls
  hidden. Press any key to show them. ».

## Subtitles

`media_kit_video` draws its own subtitle line; it is turned off (`SubtitleViewConfiguration(visible:
false)`) and `PlayerSubtitles` draws the lines of `Player.stream.subtitle` as ui-spec 6.12 says,
through `SubtitleBox` (`lib/subtitle_style.dart`): by default a black 78 % box (`scrim`), radius 8,
centred, at most 800 wide, padding 24 × 14, in the `subtitle` text style of the theme (bold white 40,
[default theme](default-theme.md#text-styles)).

- The size, the text colour and the background follow the subtitle style of the active profile
  ([settings](settings.md#subtitles)), at once when it changes. `PlayerPage` gets it as a
  `ValueListenable<SubtitleStyle>` from `SalonApp`, so a video sent from the phone uses it too. The
  box gets wider in proportion to the size (1600 at 200 %), so a line holds about as many words. With
  no background the text gets a black outline, so it stays readable on a light picture.
- The delay is libmpv's (`sub-delay`), set from the profile, and changed for one video in the
  [track panel](track-panel.md#subtitle-delay).

- `AutoHideOverlay` builds them under the controls (its `underlay`), so they never fade with them.
  While the overlay is shown they sit 16 above the seek bar (`_Osd.controls`, the height of the seek
  bar with the ring of the theme, the times and the controls); when it hides they go down to the bottom margin of the controls
  (84), in the 150 ms of the fade, at once when animations are turned off.
- They are hidden from the screen reader, which would read them over the audio.
- The subtitles are chosen in the [track panel](track-panel.md#subtitles).

Limits are in [known-limits.md](known-limits.md).
