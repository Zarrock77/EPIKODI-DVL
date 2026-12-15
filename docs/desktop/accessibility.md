# Desktop app: accessibility

Part of the [desktop app documentation](README.md).

- Keyboard: the arrows move the focus, Enter activates, Escape (or Backspace, or Browser Back) goes
  back, on every screen, without a focus trap ([keyboard-navigation.md](keyboard-navigation.md)). The
  app opens on Home, with the focus on its menu entry until the rows are read, then on the first
  poster of the first row that has one ([home-screen.md](home-screen.md)); in a section, the first poster or row, the
  « Add a source » or Retry button and the first text field receive the focus when it opens, Play/Pause when the player opens,
  and « Back to the library » on a playback error; closing a page or a dialog gives the focus back to
  the control that opened it, and each section of the app shell keeps its last focused element
  ([app-shell.md](app-shell.md)).
- Visible focus without relying on color: the ring of the theme (5 px, 6 px outside the element in
  Veillée, 6 px in Repère) around the focused menu entry, poster, settings row and `DvlButton`; the
  focused poster also grows by 5 %. The cards (profiles, sources) have an outline of the same width
  and grow too, and the Material buttons a side of that width
  ([default theme](default-theme.md#focus)).
- Menu: a `navigation` region named « Main menu », each entry a link with its focused and selected
  states; the open entry also has a fill, a marker bar and a bold label (not colour alone). The open
  section is the `main` region, named after it.
- Animations: with « Reduce animations » ([settings.md](settings.md#reduce-animations)), or when the
  system turns animations off (reported on Linux only, see [known-limits.md](known-limits.md)),
  nothing moves: the page changes, the dialogs, the growth of the focused poster or tile, the scrolls
  and the fade of the player overlay are instant, and a loading sign is a text
  ([default-theme.md](default-theme.md#motion)). Nothing flashes, with or without it
  ([below](#flashing)).
- Spoken labels: each tile is a button named with its label and rating (`Semantics`). Its node
  also carries the focused state (a screen reader follows the node flagged as focused) and the
  selected state (the item shown in the details); the loading indicator, the posters and the seek bar have labels; the title of the
  player is a header; icon buttons have a tooltip and the same text as the semantic label of their icon,
  which is their spoken name (NVDA on Windows does not read a tooltip).
- Home: each row title is a heading of level 2, and each poster says its kind (the row mixes movies
  and series), its state and the time left (« Spring, movie, in progress, 9 minutes left, 2 of 2 »);
  the progress bar is never the only sign of the state ([home-screen.md](home-screen.md#screen-reader)).
- Player: every control has a spoken name (« Back 10 seconds », « Volume up », « Mute »...); the seek
  bar is a slider whose value is « 6:12 of 14:48 », with the values after Left and Right; a seek, a
  volume change, mute and play/pause are announced with the new value (« Forward 10 seconds, 6:22 »,
  « Volume 85 % », « Muted », « Paused »), through `announce` (`lib/speech.dart`). The volume
  level is written on screen, so muting does not rely on the icon alone. The audio tracks are 2 key
  presses away (Menu), each one read with its place in the list, the one that plays marked with a
  check and the `selected` state, and a choice announced politely
  ([track-panel.md](track-panel.md#accessibility)). The subtitles stay above the controls and are
  hidden from the screen reader ([player-overlay.md](player-overlay.md#subtitles)).
- Time (WCAG 2.2.1): the player overlay hides on a timer only while the video plays, never while a
  screen reader is on (semantics turned on by an assistive technology, or `accessibleNavigation`) or
  animations are turned off (« Reduce animations », or the system). Hidden by Back, it is read as « Player controls hidden. Press any key to
  show them. », and Play/Pause gets the focus each time it comes back. While it is shown, the arrows
  and Tab only reach its controls, never the node that holds the focus while it is hidden (WCAG
  2.4.7, visible focus).
- Playback error: the view says what happened and what to do, its title has the alert icon and a
  heading role, « Back to the library » gets the focus, and the whole message is announced at once
  with an assertive announcement (it interrupts the screen reader). Its texts reach 4.5:1 against
  the box, and its error edge 3:1 against the black of the player, in the app theme (tested).
- Warnings are written out as text next to an icon.
- The profile screens announce their title when they open, and their refusals; an avatar choice is
  announced with its name and its selected state, and the chosen one is also written « Chosen »
  ([profiles.md](profiles.md)). The profile chip of the header is a button « <name>, profile, opens
  a menu » with the focus ring; its menu is a named route whose options are buttons, and Back gives
  the focus back to the chip.
- Text uses the TV styles of the specification, nothing under 24 canvas pixels, scaled with the
  screen; the system text size applies on top ([default-theme.md](default-theme.md#text-size)).
- Posters: each one is a button named « title, year, state, position » (« Spring, in progress,
  9 minutes left, 2 of 120 »); one not loaded yet is « Loading, 57 of 120 ». The library states say
  what happens in text: loading and indexing in a live region, an error in an alert with an icon and
  a title, never by colour alone ([library-and-player.md](library-and-player.md)).
- Started and watched marks: an icon and a word (« Started », « Watched ») on a black backing that
  keeps 4.5:1 on any poster (tested), and the time left written next to the bar on rows and pages;
  the state is in the spoken label ([watch-marks.md](watch-marks.md)).
- Detail pages: the title is a heading of level 1, « Cast » of level 2; the facts and the rating are
  written (« Rated 6.5 out of 10 »); « Resume » is named with its position (« Resume at 12
  minutes ») and has the focus; the page scrolls with Up and Down when nothing more is focusable that
  way; no overflow at 150 % text (tested) ([detail-pages.md](detail-pages.md)).
- Series page: each episode is a button named « Episode 2, The title », with its state and its
  place in the season (« 2 of 8 »); each season chip a button with its selected state, the chosen
  one also has a check icon and a bold label ([series-page.md](series-page.md)).
- Headings (ui-spec 10): the title of each screen, page and dialog is a heading of level 1 (the
  section of the app shell, « Who is watching? », the profile form, the sources page, the folder
  picker, the player, the playback and startup errors, the dialogs); the titles inside a screen are
  of level 2 (the rows of Home, « Cast », the Eyebrow titles of Settings, « Avatar »).
- Lists give the place of each item, after its name: posters and rows (« 2 of 120 »), profile
  cards (« Sam, profile, 2 of 2 »), episodes, paired phones (« Revoke Pixel 8, 1 of 2 »), sources
  (« Remove Films, 1 of 2 ») and folders (« Films, 1 of 2 »). The menu entries, the tabs of Settings
  and the avatar choices are fixed sets of controls and do not.

Checked with NVDA on Windows and Orca on Linux: see [screen-reader-check.md](screen-reader-check.md).
For a person with no screen reader, the « Speech » switch of Settings, « Accessibility », turns on a
built-in speech synthesis that reads the focus and the announcements on every screen, on Windows and
Linux ([screen-reader-check.md](screen-reader-check.md#built-in-speech-synthesis)). A change that
does not follow a key is announced with `announce` (`lib/speech.dart`), which also feeds it.

## Flashing

WCAG 2.3.1: nothing flashes more than 3 times in a second, unless the part that flashes is small (25 %
at most of any zone a third of the screen wide and high). The films themselves are not concerned.

Checked on **2026-12-14** (#485), on the pictures the app draws, with each key held for one second at
the repeat rate of Windows (30 per second): 60 pictures per second, the changes of luminance counted as
WCAG defines a flash, and the worst zone of the screen kept.

| Key held | With « Reduce animations » | Without it |
|---|---|---|
| Arrows on the profiles, Home, the menu, the Movies grid, Settings and the player | No point flashes more than 2 times | Under the limit: 17 % of the zone at worst (a row of Home that scrolls sideways) |
| Enter on a row that opens a dialog, **before** the fix | 15 flashes, 74 % of the zone: **refused** | 14 flashes, 28 % of the zone: **refused** |
| Enter on the same rows, a switch, a theme, Play/Pause, after the fix | 1 flash at most | 1 flash at most |

The fix: a held Enter or Back acts once ([keyboard-navigation.md](keyboard-navigation.md#keys)). M and
Play/Pause in the player act once too. The cursor of a text field blinks once per second.

Limits of this check: it was made in the widget tests, where each letter is a filled box (more
contrast than the real text), and the posters had no image yet. To do again once the grids show the
posters (#279): pictures that pass quickly under a held arrow may flash.

## Rules for new widgets

Learnt from the NVDA check; a label alone is not enough.

- Never put the name of a control only in a tooltip: NVDA on Windows does not read it. Give an icon
  its `semanticLabel`, or wrap the control in `Semantics(label:)`.
- `excludeSemantics: true` also drops the focused and selected states of the children: a custom
  widget that uses it sets `focusable`, `focused` and `selected` itself.
- A change that does not follow a key press (an error, a command from the phone) must be announced:
  `announce(context, text)` (`lib/speech.dart`), which also reaches the built-in speech. A `liveRegion` alone is not read by Orca on Linux (checked
  on the pairing code), so announce explicitly.
- A new button is a `DvlButton` (`lib/components.dart`), a new focusable element draws `FocusRing`;
  a new screen needs nothing more to get the keys ([keyboard-navigation.md](keyboard-navigation.md)).
- Every new interactive widget gets a widget test of its semantics (`isSemantics`), a new screen
  (or a new state of one: an error, a dialog) a call to `expectReadableFocus` in its test (below),
  and a PR that changes the UI gets a quick pass with NVDA, started before the app.
- A movement goes through the shared parts of [default-theme.md](default-theme.md#motion)
  (`showDvlDialog`, `LoadingSign`, `DvlMotion.of`), or « Reduce animations » does not stop it.
- A screen or dialog title is a heading of level 1 (`ScreenTitle`, or `Semantics(header: true,
  headingLevel: 1)`), a title inside it level 2; an item of a list says its place, « 2 of 8 ».

## Checked by the tests

`test/semantics_check.dart` holds `expectReadableFocus(tester)`. Called with the semantics on
(`tester.ensureSemantics()`), it reads the screen as it is at that moment and fails when:

- a focusable node has no label, no role (button, link, toggle, checkbox, slider, text field,
  image, header) or, for a slider, no value;
- a focus node the arrows or Tab can reach, on the page or dialog on top, is read as a node that is
  not focusable: the screen reader would not follow the focus there (a `Focus` under
  `excludeSemantics`, for example);
- two nodes are flagged as focused;
- a dialog is named « Alert », the default of `AlertDialog`, instead of its title (`semanticLabel`);
- a heading is merged with the texts around it: the player title was read with the times and the
  volume (« Big Buck Bunny 1:05 80 % »); such a heading needs `container: true`;
- a heading has no level, or no heading of level 1 titles the screen.

It runs in the tests of every screen: each section of the app shell, Home (with rows, empty, with a
row in error), the Movies grid (also a failed page, the empty library and the unreachable daemon),
the movie and series pages, the resume dialog, « Who is watching? » and « Quit DVL? », the profile
form and the manage mode, the profile menu, Settings (every panel, the confirmation, the pairing
dialog, the errors), the sources page, the folder picker and the share form, the startup error screen,
the player controls, the track panel and the playback error. The states a screen must show (`selected` on the open menu entry,
`toggled` on a switch) stay checked by the screen's own `isSemantics` tests: the helper cannot know
which states apply.

Not done yet: contrast is measured against the 4.5:1 rule only on the startup error screen and the
playback error view (widget tests). The 48 dp touch target rule applies to the mobile app, not here.
