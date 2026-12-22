# Desktop app: extensions

Part of the [desktop app documentation](README.md).

The Extensions entry of the [app shell](app-shell.md) lists the installed extensions, and opens the
page of one, where its settings are changed with the keyboard (screens T17 and T19 of the
[interface specification](../design/ui-spec.md)). The daemon keeps the values and sends them to the
extension ([daemon: extension settings](../daemon/extension-runtime.md#settings)); the app only
shows them and sends the changes.

## Files

| File | Role |
|---|---|
| `lib/extensions_section.dart` | `ExtensionsSection` (the list), `ExtensionPage` (the page of one extension and its settings), `extensionStateWords` |
| `lib/setting_row.dart` | The setting row of ui-spec 6.8 shared with [Settings](settings.md): `SettingRow` (with its measures), `StatusLine`, `SettingSaves` |
| `lib/daemon_client.dart` | `InstalledExtension`, `ExtensionSetting`, and `extensions()`, `extensionSettings(id)`, `changeExtensionSetting(id, setting, value)` |
| `test/extensions_section_test.dart` | Widget tests: the list and its states, each kind of setting with the arrows and Enter, a refusal, the focus, the labels, 150 % text |

## The list

`ExtensionsSection` reads `GET /extensions` when the section opens, and again when the page of an
extension closes (its state may have changed meanwhile). One row per extension: its name, and under
it « Version 1.2.0 · Running ». The state is always in words:

| State of the daemon | Words |
|---|---|
| `running` | Running |
| `stopped` | Stopped |
| `failed` | Stopped after a failure |
| `installed` | Not started |
| any other (a newer daemon) | Unknown state |

The first row has the focus. Enter opens the page of the extension; Back there comes back to its row.
While the list loads, a progress indicator (none when « Reduce animations » is on) and « Loading the
extensions… »; with no extension, the empty state « No extension installed »; when the daemon does
not answer, an alert with its message and **Retry**, focused.

## The page of an extension

`ExtensionPage` covers the whole screen: the name of the extension as the title, its version and
state under it, then « Settings » and one row per setting of its manifest, in its order. The first
row has the focus. Each kind of setting is drawn as follows:

| Kind | Drawn as | Keys |
|---|---|---|
| `choice` | A value picker (`ValuePicker`, ui-spec 6.8) showing the label of the choice | Left and Right go to the previous or next choice |
| `number` with whole `min` and `max` at most 100 steps apart, and a whole value | A value picker, step 1 | Left and Right |
| any other `number` | A field, « A number, from 0 to 9000. Enter applies it. » under it | Type, then Enter |
| `text` | A field | Type, then Enter |

- A change applies at once: the row shows the new value and « <value>. Setting applied. » is
  announced. Then it is sent (`PATCH /extensions/{id}/settings`, one setting at a time); changes of
  one row are sent in order (`SettingSaves`).
- A field keeps the focus after Enter. Up and Down leave it ([keyboard-navigation.md](keyboard-navigation.md)).
  What is typed in a number field is read with a comma or a dot; anything else is refused before it
  is sent: « Not applied: type a number, such as from 0 to 9000. »
- A refusal of the daemon (a value out of its bounds, a text too long, an extension whose files are
  damaged) is written under the row with an error sign, « Not applied: <reason> », and read out with
  the name of the setting. The settings are then read again, so the row shows the value the daemon
  kept, unless it was changed again meanwhile; the other rows stay as they are, with what is being
  typed in them. The focus stays on the row. When the extension no longer has this setting (it was
  updated meanwhile), the new list replaces the old one.
- An extension without settings shows « No settings » and a **Back** button, focused. Settings that
  cannot be read show an alert with **Retry** (focused) and **Back**.

## Accessibility

- Every row is a single focus stop read as one element: the row of the list says « Weather, version
  1.2.0, Running, 2 of 3 »; a picker row is a slider named after the setting, with its value and
  the values before and after it; a field says the name of the setting as its label and the help under it as its
  hint.
- The focus is the ring of ui-spec 6.1 around the whole row, also while its field is typed in.
- The state of an extension and a refusal are written in words, never shown by a colour alone; a
  refusal has an icon too.
- The names, labels and choices are written by the author of the extension: they wrap. A choice too
  long for its row wraps under its chevrons; the tests check 150 % text without overflow.
- Each change and each refusal is announced (`announce`), so the built-in speech and a screen reader
  say it ([screen-reader-check.md](screen-reader-check.md)).

## Known limits

- Installing, removing, starting or stopping an extension is not on this screen yet: the list only
  shows what is installed (the catalogue T18 is not built).
- A setting is sent alone: changing two values is two requests, and the extension gets
  `settings.changed` twice.
- A refused value in a field is replaced by the value the daemon kept: what was typed is lost.
- The labels of the extensions are not translated; they are shown as the manifest writes them.
- Checked in the semantics tree of the widget tests, not yet with NVDA or Orca.
