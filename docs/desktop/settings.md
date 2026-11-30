# Desktop app: settings

Part of the [desktop app documentation](README.md).

The settings screen (`lib/settings_page.dart`, `SettingsPage`) is the content of the Settings entry of
the [app shell](app-shell.md). It follows the
[interface specification](../design/ui-spec.md) (6.8, screens T20 to T27): the list of sections
on the left (one tab per section), a 2 px separator, and the panel of the open section on the right.

## Sections

There is one section for now, **Devices and remote** (T26). Its panel holds:

- **Pair a phone**: a row that opens `PairingDialog` ([pairing.md](pairing.md)). The list of phones
  is reloaded when the dialog closes, so a phone paired meanwhile shows up.
- **Paired phones**: one row per phone of `DaemonClient.devices()` (`GET /devices`), its name, its id
  below (« ID 3f9a1c2b », also spoken as the row's hint, so two phones with the same name are told
  apart) and « Revoke » at the right. Enter opens a confirmation (« Revoke <name>? », « This phone
  (ID <id>) will lose access and will have to pair again. ») with the focus on **Cancel**, the safe
  action (ui-spec 6.11). Revoke calls `revokeDevice(id)` (`DELETE /devices/{id}`), takes the phone out
  of the list at once and reloads it. The focus goes to the row that takes its place, to « Pair a
  phone » when none is left, or to **Retry** when the reload fails: it is never lost (ui-spec 8).
- « No phone is paired. » when the list is empty; while it loads, a progress indicator named
  « Loading the paired phones ».
- A daemon refusal is written in text with an icon: for the list, its message and a **Retry** row; for
  a revocation, « <name> could not be revoked: <reason> », and the phone stays in the list.
- The result of a revocation (« Pixel 8 was revoked. » or the refusal) is written under the list with
  an icon (a check or an error sign), so it is not shown by colour alone.

The other sections of T20 to T27 (accessibility, subtitles, display and themes, playback, profile,
parental control, system) come with their own user stories; each one adds a tab and its panel.

## Keys

| Where the focus is | Key | Effect |
|---|---|---|
| Opening Settings | Enter on the menu entry | The focus goes to the first row of the panel (« Pair a phone »), as the specification asks (7, T20 to T27). |
| Panel | Up, Down | Previous or next row. |
| Panel | Left | To the tab list. |
| Panel | Enter | Runs the row: opens the pairing dialog, or the confirmation of a revocation. |
| Panel | Back | To the tab list. |
| Tab list | Enter | Into the panel of the tab, on its first row. |
| Tab list | Left, Back | To the menu ([app-shell.md](app-shell.md)), then Home. |
| Dialog | Back | Closes it; the focus goes back to the row that opened it. |

After a revocation the revoked row is gone: the focus goes to the row that takes its place (the next
phone, or the previous one for the last phone), or to « Pair a phone » when no phone is left.

How: the tab list and the panel are in a `FocusTraversalGroup` with an `OrderedTraversalPolicy`, the
panel first, so the first focus of the section (what the shell looks for when it is opened) is the
first row of the panel; Tab follows the same order (panel, then tabs, then the menu). The panel has
its own `BackAction` (see [keyboard-navigation.md](keyboard-navigation.md)) that focuses the tab.

## Look

Measures of ui-spec 6.8, as named constants at the top of `settings_page.dart` (canvas pixels):

- Tab 360 wide, at least 59 high, radius 16, icon 28, gap 16, padding 24; the open tab has the
  `surface2` fill, a 6 × 36 marker bar in `accent` (radius 3) and a bold label.
- Separator 2 wide in `surface2`, 20 after the tab list; the panel 22 after it.
- Setting row: `surface` fill, radius 16, padding 28, at least 78 high, gap 10 between rows; icon 32,
  name bold, description in `textSecondary` 6 below; chevron 24 at the right of a link row.
- Each section of the panel starts with an Eyebrow title (bold, upper case, letter spacing 3,
  `accent`).
- The focus is the ring of ui-spec 6.1 (`FocusRing`, 5 px, 6 px away) around the whole row or tab.
  The list and the tab keep 11 px free around them so the ring is not clipped.
- The confirmation dialog keeps the current `AlertDialog` and the 4 px `focusRing` of the other
  dialogs.

Colour roles come from the Material colour scheme until the default theme (#174), mapped as in the
app shell: `surface2` = `surfaceContainerHighest`, `surface` = `surfaceContainer`, `accent` =
`primary`, `text` = `onSurface`, `textSecondary` = `onSurfaceVariant`.

## Accessibility

- The screen title « Settings » is a heading of level 1, each Eyebrow title a heading of level 2
  (read in normal case, « Devices and remote »).
- Each row is one button whose name says what Enter does: « Pair a phone » (with its description as
  hint), « Revoke Pixel 8 », « Retry ». The tab is a selected button.
- The result of a revocation is announced (`SemanticsService.sendAnnouncement`): the focus stays on a
  row, and a live region alone is not read by Orca ([accessibility.md](accessibility.md)).
- Every state is written in text with an icon (empty list, refusal, result).

## Tests

`test/settings_page_test.dart`, with the `FakeClient` of `test/home_page_test.dart` (its
`revokeError` makes the daemon refuse a revocation):

- the list, each row named « Revoke <name> », the focus on « Pair a phone » at opening;
- the empty list;
- the confirmation: Cancel focused, Cancel keeps the phone and the focus on its row;
- Revoke removes the phone, writes and announces it, and focuses the next row;
- a reload that fails after a revocation: the phone is gone and Retry has the focus;
- two phones with the same name show their ids, spoken as the hint, and the confirmation names the id;
- a refused revocation is written and announced, the phone stays;
- a refused list is written, Retry asks again;
- the whole path from Home with the arrows, Enter and Back only: open Settings, pair (the code
  shows, Back closes the dialog on its row), revoke a phone (Right from Cancel to Revoke), then Back
  to the tab list, the menu and Home;
- Enter on the tab goes into the panel, Left goes back to it;
- the text colours of the screen against their fills: 4.5:1 at least.

## Known limits

- The measures are canvas pixels, not scaled to the screen height, and the colours are the Material
  roles listed above, like the app shell (#174).
- The key hint bar of the shell says « Back: Menu » in the panel, where Back goes to the tab list.
- The built-in speech synthesis (`SPEECH=true`) does not read the settings rows.
- Checked with tests only: not yet with a real screen reader, and the contrast is computed from the
  Material scheme, not measured on a screen.
