# Mobile app: accessibility

Part of the [mobile app documentation](README.md). The rules are ui-spec
[section 9](../design/ui-spec.md#9-phone-remote) and [section 10](../design/ui-spec.md#10-accessibility-rules);
the look is in [theme.md](theme.md).

## Implemented and tested

- **Touch targets**: every button, row, tab and icon button is at least 48 x 48 dp, buttons at least
  8 dp apart. `test/accessibility_test.dart` runs `androidTapTargetGuideline` on every screen.
- **Labels**: every target has an accessible name (`labeledTapTargetGuideline`). Buttons show a
  text label; the Settings icon button is named by its tooltip; each daemon row is a `Semantics`
  button "Open <name>, <host> port <port>" with its visible texts excluded, to avoid a double
  announcement. The pairing fields have visible labels that screen readers read; validation errors
  appear under the field.
- **Contrast**: colours are the Veillée roles (style guide pairs, 4.5:1 for text);
  `textContrastGuideline` runs on every screen and a unit test checks the pairs the phone uses.
- **No colour alone**: an error is an `AlertBox` with an icon and a written title ("Code refused",
  "No answer"), then what to do; the connection state is written ("Connected").
- **Announcements**: alerts are live regions, announced when they appear; so are the connection chip
  and, when its title changes, the [now playing card](now-playing.md#accessibility), read as one
  sentence.
- **Headings**: the media center name of the status line, the tab titles and the Settings sections
  are headings.
- **Tabs**: Material `NavigationBar`: each tab is announced with its position ("Remote, Tab 1 of
  4") and its selected state.
- **Text size**: the system font size is followed without limit; every screen is rendered at 200 %
  in a test without overflow.

- **QR code**: scanning is optional, the typed code is a complete path. The scan screen explains
  what to aim at, names the preview "Camera preview", and shows as `AlertBox` a refused camera and
  a QR code that is not ours or of another version; the pairing form announces "QR code read" once
  the code is filled in.
- **Launch**: "Connecting to <name>…" is a live region; "<name> not found" is an `AlertBox` with the
  "Reconnect to <name>" button. Both screens are in `accessibility_test.dart`.
- **Vibration**: a press of the remote gives one light impact (`HapticFeedback.lightImpact`, no
  package and no Android permission), from `haptics.press()` in `lib/haptics.dart`. The "Vibration"
  switch of Settings, on by default, turns it off: TalkBack gets its name, its state and the
  sentence under it, saying that Android can turn off touch vibration for all apps. The choice is
  kept on the phone (`flutter_secure_storage`); if the storage fails, the app goes on and the choice
  lasts until it is closed. `test/haptics_test.dart` covers it. Checked on a Galaxy S8 that the setting is
  there and the buttons work; **how it feels is not checked**, Android gives no count of its vibrations.

- **Track lists**: each row is at least 48 dp; the current track has a check mark and the selected
  state; why there is nothing to choose is a live region; "Close" is a button.

## Not done yet

- A TalkBack pass on a real phone (#165).
- The visible focus ring of ui-spec 6.1 (5 dp, 6 dp away) for a keyboard or switch access: the
  phone keeps the Material focus highlight for now (#165).
