# Mobile app: accessibility

Part of the [mobile app documentation](README.md).

- Each daemon row is a `Semantics` button with the label "Open <name>, <host> port <port>" and a
  tap action; the visible texts are excluded to avoid a double announcement.
- The pairing fields have visible labels ("Pairing code", "Device name") that screen readers read;
  validation errors appear under the field.
- Error and status messages are live regions, so a screen reader announces them when they appear.
- Touch targets are at least 48 dp (`ListTile.minTileHeight`, minimum size of buttons, height of
  the fields), checked by widget tests.
- Colors come from the Material 3 scheme; tests check that text/background pairs, including the
  error text, reach 4.5:1. Errors are text, never a color alone.
- Not done yet: a test with large system text, and a TalkBack pass on a device.
