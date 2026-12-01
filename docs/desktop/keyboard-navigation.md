# Desktop app: keyboard navigation (10-foot UI)

Part of the [desktop app documentation](README.md).

The app is driven from a sofa with the arrows, Enter and Back: no mouse is needed. It starts full
screen.

## Keys

| Key | Effect |
|---|---|
| Arrows | Move the focus to the nearest control in that direction. With nothing in that direction, the focus stays. |
| Enter, numpad Enter, Space, Select | Activate the focused control (play the item, press the button). |
| Escape, Browser Back (the Back key of a PC remote), Backspace outside a text field | Back: close the dialog or the page on top. On « Who is watching? », the first screen, it asks « Quit DVL? »; opened from the profile menu, it goes back to the app ([profiles.md](profiles.md)); on the app shell, it goes from the content to the menu, then to Home ([app-shell.md](app-shell.md)); in Settings, from the panel to the tab list first ([settings.md](settings.md)). |
| Tab, Shift+Tab | Next or previous control, in reading order (row by row, left to right); at the end of a section, on to the profile chip of the header, then the menu. |

In a text field, Left and Right move the cursor and Backspace deletes a character; Up and Down leave the
field.

In the player, the focus starts on Play/Pause. On the seek bar, Left and Right move by 10 seconds;
Up and Down leave the bar. These keys work wherever the focus is in the player:

| Key | Effect |
|---|---|
| `+` (main keyboard or numpad) | Volume up by 5 |
| `-` | Volume down by 5 |
| `M` | Mute, or sound on again |
| Play/Pause media key | Play or pause |

They are matched by the character typed, so they also work on an AZERTY keyboard. The volume keys of a
keyboard or of a PC remote are not used: Windows already changes the system volume with them, and the
player volume would change twice.

The overlay of the player hides 5 s after the last key while the video plays
([player-overlay.md](player-overlay.md#automatic-hiding)). While it is hidden:

| Key | Effect |
|---|---|
| Any key but Back and Play/Pause | Shows the overlay only, with the focus on Play/Pause |
| Play/Pause media key | Plays or pauses, and shows the overlay |
| Back | Leaves the player |

While it is shown, the first Back hides it.

## How it works

`FocusNavigation` (`lib/focus_navigation.dart`) is the shared focus manager. `SalonApp` puts it in the
`MaterialApp` builder, above the navigator, so every page and dialog gets the same keys. Flutter
already maps the arrows, Enter and Tab (`WidgetsApp` default shortcuts); `FocusNavigation` adds:

- **`BackIntent`**: its action (`BackAction`) calls `maybePop` on the navigator of the focused widget,
  which closes a dialog or a page (a page with a `PopScope` can refuse). Backspace maps to a
  `BackIntent` that is disabled inside a text field, so the key goes on to the field and deletes. The
  keys are listed once, in `backKeys`. A screen that goes back inside itself first puts an action of
  its own for `BackIntent` in an `Actions` widget around that part, and Flutter uses the action
  nearest to the focused widget: the app shell puts a `BackAction(onBack)` to go from its content to
  its menu, the settings screen from its panel to its tab list, and the player hides its overlay on
  the first Back.
- **Up and Down out of a text field**: they map to `DirectionalFocusIntent(ignoreTextFields: false)`.
- **The directional navigation mode** (`MediaQuery.navigationMode`, the mode meant for TVs): a slider
  then keeps only Left and Right (it takes the four arrows otherwise, a trap for arrow-only use), and a
  disabled control can still get the focus, so a screen reader can still read it.

When a page or a dialog closes, the focus goes back to the control that had it on the screen below
(Flutter keeps it per route): the item that started the player, the button that opened the dialog.

The phone remote will go through the same code: ADR 0003 (section 8) relays its keys to the app as if
they were pressed on the keyboard. That relay is not built yet.

## Focus look

The focus can be seen from 3 m away and never relies on color alone (`lib/focus_style.dart`):

- `FocusableCard` (the sources of the sources page): a 4 px white outline (1 px translucent white otherwise) and a
  card 5 % bigger (`FocusableCard.focusedScale`). The growth lasts 150 ms, and is instant when the
  system turns animations off (`MediaQuery.disableAnimations`). The card is a button for a screen
  reader, with its spoken label and its focused and selected states (see [accessibility.md](accessibility.md)).
- `focusRing` (every button): a 4 px white side on the focused button.
- `FocusRing` (the menu entries, the posters, the settings rows and the `DvlButton` buttons): the ring of the
  [interface specification](../design/ui-spec.md) (6.1), a 5 px stroke 6 px outside the element, in
  the `onSurface` colour of the theme. The cards and buttons above move to it with the default theme.

## Full screen

After the first frame, `main()` calls `defaultEnterNativeFullscreen()` from `media_kit_video`, which
covers the whole monitor (no frame, no taskbar) on Windows and Linux. `--dart-define=WINDOWED=true`
keeps a window, for development (see [configuration.md](configuration.md)).

Checked on Windows 10 on 2026-10-30 with a debug build: the window covers the 1920x1080 screen, and a
1280x720 window with `WINDOWED=true`. Not checked on Linux.

## Tests

`test/focus_navigation_test.dart`, listed in [run-and-test.md](run-and-test.md). Limits are in
[known-limits.md](known-limits.md).
