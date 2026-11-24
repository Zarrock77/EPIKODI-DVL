# Desktop app: accessibility

Part of the [desktop app documentation](README.md).

- Keyboard: the arrows move the focus, Enter activates, Escape (or Backspace, or Browser Back) goes
  back, on every screen, without a focus trap ([keyboard-navigation.md](keyboard-navigation.md)). The
  app opens with the focus on the Home entry of the menu; in a section, the first item, the back
  button, the Retry button and the first text field receive the focus when it opens; closing a page
  or a dialog gives the focus back to the control that opened it, and each section of the app shell
  keeps its last focused element ([app-shell.md](app-shell.md)).
- Visible focus without relying on color: a 4 px white outline on the focused tile (1 px translucent
  white otherwise) which also grows by 5 %, a 4 px white side on the focused buttons, and the 5 px
  ring of the specification around the focused menu entry.
- Menu: a `navigation` region named « Main menu », each entry a link with its focused and selected
  states; the open entry also has a fill, a marker bar and a bold label (not colour alone). The open
  section is the `main` region, named after it.
- Animations: the only one (the growth of the focused tile) is instant when the system turns
  animations off.
- Spoken labels: each tile is a button named with its label and rating (`Semantics`). Its node
  also carries the focused state (a screen reader follows the node flagged as focused) and the
  selected state (the item shown in the details); the loading indicator, the posters and the seek bar have labels; the title of the
  player is a header; icon buttons have a tooltip and the same text as the semantic label of their icon,
  which is their spoken name (NVDA on Windows does not read a tooltip).
- Warnings are written out as text next to an icon.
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

Not done yet: no contrast measurement against the 4.5:1 rule, no setting of the app itself to disable
animations (the system setting is followed). The 48 dp touch target rule applies to the mobile app, not here.
