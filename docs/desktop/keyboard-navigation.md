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

Held down, the arrows repeat. Enter and Back (and their other keys) act once: one press is one action.
Otherwise the press that opens a dialog also presses its first button, then opens it again, and the
screen flashes 15 times per second ([accessibility.md](accessibility.md#flashing)). Space and Backspace
still repeat in a text field.

In the player, the focus starts on Play/Pause. On the seek bar, Left and Right move by 10 seconds;
Up and Down leave the bar. These keys work wherever the focus is in the player:

| Key | Effect |
|---|---|
| `+` (main keyboard or numpad) | Volume up by 5 |
| `-` | Volume down by 5 |
| `M` | Mute, or sound on again |
| Play/Pause media key | Play or pause |
| Menu (the context menu key) | Open « Subtitles and audio » ([track-panel.md](track-panel.md)) |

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
- **One action per press**: a `Focus` above every screen drops the repeats of the keys that activate or
  go back, except Space and Backspace in a text field. It also stops a held Enter in a multi-line text
  field and a held Space on a slider or a stepper (no screen has one today). A control that needs these
  repeats handles the key in its own `onKeyEvent`, which is called first.

When a page or a dialog closes, the focus goes back to the control that had it on the screen below
(Flutter keeps it per route): the item that started the player, the button that opened the dialog.

## The remote of a phone

The phone sends its keys to the daemon (`POST /remote/key`), which relays them on the player channel
([player-channel.md](player-channel.md#commands)). Each one acts as a keyboard key, on whatever screen
has the focus:

| Phone key | Keyboard key |
|---|---|
| Up, Down, Left, Right | The arrows |
| OK | Enter |
| Back | Escape |
| Play/Pause | The Play/Pause media key |
| Home | None: closes every page and dialog above the first screen (the player too, which stops the video); on the app shell, opens Home with the focus in it |

`SalonApp` listens to `PlayerLink.keys` and calls `pressKey` (`lib/focus_navigation.dart`) with the
keyboard key of `remoteKeyboardKeys` (`lib/main.dart`). For Home it closes the pages itself, so Home
also stops a video cast on « Who is watching? » or on the daemon error screen, before the app shell
exists; the app shell then opens its Home section, since it alone knows its sections.

`pressKey` gives the key the path the keyboard does: a key down then a key up, to the focused node then
up its ancestors until one handles it, the walk `FocusManager` does with a real key. The same
`Shortcuts`, `Actions` and `onKeyEvent` handlers act, so a phone key moves the focus, activates, goes
back, seeks on the seek bar, shows the hidden overlay of the player or plays and pauses exactly as the
keyboard does, and the screen reader announces the same focus. Two choices:

- **Through the focus tree, not a faked platform event.** Feeding the event to the engine
  (`KeyEventManager`) would also update `HardwareKeyboard`, which tracks the keys held down: a phone key
  could then cross a real key held at the same time and break that state. Invoking the intents directly
  (`DirectionalFocusIntent`, `ActivateIntent`, `BackIntent`) was not enough either: the seek bar and
  the hidden overlay read the keys themselves (`onKeyEvent`), and they would act differently from the
  keyboard.
- **While the window is not in front.** Another window in front (a click elsewhere, a notification)
  makes the app `inactive`, and `FocusManager` then parks the focus on its root scope until the window
  comes back: a phone key would reach no widget, and `Shortcuts` read the primary focus anyway.
  `pressKey` first asks the root scope for the focus, which finds the widget its scopes remember (the
  one that had the focus, or the one before it if that page closed), so the phone keeps working; back
  in front, the window keeps that focus.
- **The global key handlers.** A widget that watches every key with `HardwareKeyboard.addHandler` does
  not see a phone key, so it adds the same handler to `remoteKeyHandlers`: the player overlay does,
  so that a phone key also keeps it shown.

A phone key has no character, so it never types into a text field: Up and Down leave the field, Left
and Right move its cursor, as the keyboard keys do. A key arrives on the TV about as fast as the
network carries it; ADR 0003 aims at under 200 ms from the phone.

## Focus look

The focus can be seen from 3 m away and never relies on color alone (`lib/focus_style.dart`):

Every value comes from the theme ([default theme](default-theme.md#focus)): Veillée has a 5 px ring
6 px away and a focus scale of 1.05, Repère a 6 px ring.

- `FocusRing` (the menu entries, the posters, the settings rows and the `DvlButton` buttons): the ring of the
  [interface specification](../design/ui-spec.md) (6.1), drawn outside the element in the `focus`
  colour.
- `FocusableCard` (the profiles of « Who is watching? », the sources of the sources page): an
  outline of the ring's width in `focus` (1 px in `border` otherwise) and a card grown to the focus
  scale. The growth lasts 150 ms, and is instant when animations are off
  (`MediaQuery.disableAnimations`, [settings.md](settings.md#reduce-animations)). The card is a button for a screen reader, with its spoken label
  and its focused and selected states (see [accessibility.md](accessibility.md)).
- Material buttons (dialogs, forms): `buttonFocus`, a side of the ring's width in `focus` on the
  focused button, given by the app theme.

## Full screen

After the first frame, `main()` calls `defaultEnterNativeFullscreen()` from `media_kit_video`, which
covers the whole monitor (no frame, no taskbar) on Windows and Linux. `--dart-define=WINDOWED=true`
keeps a window, for development (see [configuration.md](configuration.md)).

Checked on Windows 10 on 2026-10-30 with a debug build: the window covers the 1920x1080 screen, and a
1280x720 window with `WINDOWED=true`. Not checked on Linux.

## Tests

`test/focus_navigation_test.dart` and `test/remote_keys_test.dart`, listed in
[run-and-test.md](run-and-test.md). Limits are in
[known-limits.md](known-limits.md).
