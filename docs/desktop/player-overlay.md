# Desktop app: player overlay

Part of the [desktop app documentation](README.md).

The controls over the video (`lib/player_page.dart`), following the player screen of the
[interface specification](../design/ui-spec.md) (6.12, screen T14). Its keys are in
[keyboard-navigation.md](keyboard-navigation.md#keys), its screen reader support in
[accessibility.md](accessibility.md).

## Layout

- `PlayerOverlay` is stateless, so it is tested without libmpv. At the top, the title; at the bottom,
  the seek bar with the elapsed time on the left and the remaining time on the right (`6:12`,
  `-8:36`), then the volume (mute, down, the level written « 80 % » or « Muted », up), back 10
  seconds, play/pause, forward 10 seconds and « Leave playback ». A dark veil sits under the text at
  the top and at the bottom. Play/Pause has the focus at start.
- It is laid out on the 1920 × 1080 canvas, which the app scales to the screen height
  ([default-theme.md](default-theme.md#scale)), so it is the same on a 720p window and on a 4K
  screen, like the error view of [playback.md](playback.md#when-a-media-cannot-be-played).
- Colours are the player roles of the theme: text and icons `playerText`, round buttons
  `playerControl`, the track of the seek bar `playerTrack` with an `accent` fill; Play/Pause is
  `accent` with `onAccent`, « Leave playback » `surface2` with `text`. The veils are the black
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
turned off.

- Hidden, its controls can be neither focused nor clicked: a node of its own holds the focus, so the
  first key only shows the overlay, and a click or a mouse move only shows it. The Play/Pause key
  also plays or pauses. Each time it shows, Play/Pause gets the focus (`playFocus`). Only hiding
  gives that node the focus: the arrows and Tab skip it (`skipTraversal`), so while the overlay is
  shown they cannot move the focus to it, where nothing would show it.
- Every key restarts the delay, also the ones a control takes itself (the seek bar takes Left and
  Right): a global `HardwareKeyboard` handler sees them all and lets them through.
- Back: while it is shown, `AutoHideOverlay` gives `BackIntent` an action that hides it; hidden, it
  gives none, so Back goes on to `FocusNavigation`, which leaves the player.
- A screen reader: only Android and iOS report one (`accessibleNavigation`), and only Linux reports
  the animation setting (`disableAnimations`, from GNOME). On Windows and Linux, Flutter turns its
  semantics on when an assistive technology first asks for them, so `semanticsEnabled` counts as a
  screen reader too (measured off on Windows with no screen reader running).

Limits are in [known-limits.md](known-limits.md).
