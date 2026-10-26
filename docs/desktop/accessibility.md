# Desktop app: accessibility

Part of the [desktop app documentation](README.md).

- Keyboard: arrow keys move the focus in the list, Enter activates it. The first item, the back
  button, the Retry button and the first text field receive the focus at start.
- Visible focus without relying on color: a 4 px white outline on the focused tile (1 px translucent
  white otherwise), and a 4 px white side on the focused player buttons.
- Spoken labels: each tile is a button named with its label and rating (`Semantics`). Its node
  also carries the focused state (a screen reader follows the node flagged as focused) and the
  selected state (the item shown in the details); the loading indicator, the posters and the seek bar have labels; the title of the
  player is a header; icon buttons have tooltips, which are their spoken name.
- Warnings are written out as text next to an icon.
- Text is 15 % bigger than the system setting (`main.dart`), applied on top of that setting.
- Posters that fail to load are simply not shown, so the app works offline.

Not done yet: no check with Orca or NVDA (the S0 prototype item), no contrast measurement against
the 4.5:1 rule, no setting to disable animations (the app has no custom animation, but this is not
a feature). The 48 dp touch target rule applies to the mobile app, not here.
