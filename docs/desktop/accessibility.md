# Desktop app: accessibility

Part of the [desktop app documentation](README.md).

- Keyboard: the arrows move the focus, Enter activates, Escape (or Backspace, or Browser Back) goes
  back, on every screen, without a focus trap ([keyboard-navigation.md](keyboard-navigation.md)). The
  app opens with the focus on the Home entry of the menu; in a section, the first item, the Retry
  button and the first text field receive the focus when it opens, Play/Pause when the player opens,
  and « Back to the library » on a playback error; closing a page or a dialog gives the focus back to
  the control that opened it, and each section of the app shell keeps its last focused element
  ([app-shell.md](app-shell.md)).
- Visible focus without relying on color: a 4 px white outline on the focused tile (1 px translucent
  white otherwise) which also grows by 5 %, a 4 px white side on the focused buttons, and the 5 px
  ring of the specification around the focused menu entry.
- Menu: a `navigation` region named « Main menu », each entry a link with its focused and selected
  states; the open entry also has a fill, a marker bar and a bold label (not colour alone). The open
  section is the `main` region, named after it.
- Animations: the growth of the focused tile and the fade of the player overlay are instant when the
  system turns animations off (reported on Linux only, see [known-limits.md](known-limits.md)).
- Spoken labels: each tile is a button named with its label and rating (`Semantics`). Its node
  also carries the focused state (a screen reader follows the node flagged as focused) and the
  selected state (the item shown in the details); the loading indicator, the posters and the seek bar have labels; the title of the
  player is a header; icon buttons have a tooltip and the same text as the semantic label of their icon,
  which is their spoken name (NVDA on Windows does not read a tooltip).
- Player: every control has a spoken name (« Back 10 seconds », « Volume up », « Mute »...); the seek
  bar is a slider whose value is « 6:12 of 14:48 », with the values after Left and Right; a seek, a
  volume change, mute and play/pause are announced with the new value (« Forward 10 seconds, 6:22 »,
  « Volume 85 % », « Muted », « Paused »), through `SemanticsService.sendAnnouncement`. The volume
  level is written on screen, so muting does not rely on the icon alone.
- Time (WCAG 2.2.1): the player overlay hides on a timer only while the video plays, never while a
  screen reader is on (semantics turned on by an assistive technology, or `accessibleNavigation`) or
  animations are turned off. Hidden by Back, it is read as « Player controls hidden. Press any key to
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
  ([profiles.md](profiles.md)).
- Text is 15 % bigger than the system setting (`main.dart`), applied on top of that setting.
- Posters that fail to load are simply not shown, so the app works offline.

Checked with NVDA on Windows and Orca on Linux: see [screen-reader-check.md](screen-reader-check.md).
On Linux, `--dart-define=SPEECH=true` also turns on a built-in speech synthesis for the library list
(for a person with no screen reader, see the same page).

## Rules for new widgets

Learnt from the NVDA check; a label alone is not enough.

- Never put the name of a control only in a tooltip: NVDA on Windows does not read it. Give an icon
  its `semanticLabel`, or wrap the control in `Semantics(label:)`.
- `excludeSemantics: true` also drops the focused and selected states of the children: a custom
  widget that uses it sets `focusable`, `focused` and `selected` itself.
- A change that does not follow a key press (an error, a command from the phone) must be announced:
  `SemanticsService.sendAnnouncement`. A `liveRegion` alone is not read by Orca on Linux (checked
  on the pairing code), so announce explicitly.
- A new list item or tile uses `FocusableCard`, a new button `style: focusRing`; a new screen needs
  nothing more to get the keys ([keyboard-navigation.md](keyboard-navigation.md)).
- Every new interactive widget gets a widget test of its semantics (`isSemantics`), and a PR that
  changes the UI gets a quick pass with NVDA, started before the app.

Not done yet: contrast is measured against the 4.5:1 rule only on the startup error screen and the
playback error view (widget tests), no setting of the app itself to disable
animations (the system setting is followed). The 48 dp touch target rule applies to the mobile app, not here.
