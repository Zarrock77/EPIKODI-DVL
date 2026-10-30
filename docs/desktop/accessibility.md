# Desktop app: accessibility

Part of the [desktop app documentation](README.md).

- Keyboard: the arrows move the focus, Enter activates, Escape (or Backspace, or Browser Back) goes
  back, on every screen, without a focus trap ([keyboard-navigation.md](keyboard-navigation.md)). The
  first item, the back button, the Retry button and the first text field receive the focus at start;
  closing a page or a dialog gives the focus back to the control that opened it.
- Visible focus without relying on color: a 4 px white outline on the focused tile (1 px translucent
  white otherwise), and a 4 px white side on the focused player buttons.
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
- Every new interactive widget gets a widget test of its semantics (`isSemantics`), and a PR that
  changes the UI gets a quick pass with NVDA, started before the app.

Not done yet: no contrast measurement against the 4.5:1 rule, no setting to disable animations (the app has no custom animation, but this is not
a feature). The 48 dp touch target rule applies to the mobile app, not here.
