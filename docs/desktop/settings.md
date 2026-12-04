# Desktop app: settings

Part of the [desktop app documentation](README.md).

The settings screen (`lib/settings_page.dart`, `SettingsPage`) is the content of the Settings entry of
the [app shell](app-shell.md). It follows the
[interface specification](../design/ui-spec.md) (6.8, screens T20 to T27): the list of sections
on the left (one tab per section), a 2 px separator, and the panel of the open section on the right.

## Sections

There are three sections, in this order: Devices and remote, Sources, Display and themes.
**Devices and remote** (T26) is open when the screen opens; its panel holds:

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

**Sources** holds one link row, « Manage the sources » (« Add or remove a folder or a network
share. »), that opens the [sources page](sources.md). When the page closes, the shell tells Movies
and Series to read the library again (`onSourcesChanged`). The sources belong to the administration
screens (T30); the tab stands for them until those exist (`shortcut:` in `settings_page.dart`).

## Display and themes

**Display and themes** (T22, user story #154, task #388) lists the themes of the app by name, one
row each, the default theme first ([themes.md](themes.md)):

- The theme shown has a check icon and « Active » at the right, and is announced as selected: it is
  not shown by colour alone. Each row is a button named « Theme <name> ».
- Enter on a row switches the whole app at once, without a restart and without animation: every
  screen takes the new colours, the focus stays on the row with its ring, and « Setting applied. » is
  read out. The choice is then saved for the active profile (`saveProfileTheme`, `PATCH
  /profiles/{id}/settings`).
- When the daemon refuses the save, « The theme could not be saved: <reason> » is written under the
  list with an error icon and read out; the theme stays shown until the app starts again. Saves run
  one after the other, so the daemon keeps the last choice, and the refusal of a choice already
  replaced is not shown.
- Opening the tab puts the focus on the row of the theme shown.
- The theme of a profile is applied when the app shell opens and when another profile is chosen
  (« Who is watching? »); a theme the app no longer has, or a daemon that cannot answer at start,
  gives the default theme, Veillée.

## Other sections

The other sections of T20 to T27 (accessibility, subtitles, playback, profile, parental control,
system) come with their own user stories; each one adds a tab and its panel.

## Keys

| Where the focus is | Key | Effect |
|---|---|---|
| Opening Settings | Enter on the menu entry | The focus goes to the first row of the panel (« Pair a phone »), as the specification asks (7, T20 to T27). |
| Panel | Up, Down | Previous or next row. |
| Panel | Left | To the open tab (not the tab nearest to the row). |
| Panel | Enter | Runs the row: opens the pairing dialog, the confirmation of a revocation, or the sources page, or shows a theme. |
| Panel | Back | To the open tab. |
| Tab list | Up, Down | Previous or next tab. |
| Tab list | Enter | Opens the panel of the tab and goes to its first row (« Pair a phone », « Manage the sources »), or to the theme shown. |
| Tab list | Left, Back | To the menu ([app-shell.md](app-shell.md)), then Home. |
| Dialog | Back | Closes it; the focus goes back to the row that opened it. |

After a revocation the revoked row is gone: the focus goes to the row that takes its place (the next
phone, or the previous one for the last phone), or to « Pair a phone » when no phone is left.

How: the tab list and the panel are in a `FocusTraversalGroup` with an `OrderedTraversalPolicy`, the
panel first, so the first focus of the section (what the shell looks for when it is opened) is the
first row of the panel; Tab follows the same order (panel, then tabs, then the menu). The panel has
its own `BackAction` (see [keyboard-navigation.md](keyboard-navigation.md)) and a Left action that
focus the open tab: the default move of Left would go to the tab nearest to the row.

## Look

Measures of ui-spec 6.8, as named constants at the top of `settings_page.dart` (canvas pixels):

- Tab 360 wide, at least 59 high, radius 16, icon 28, gap 16, padding 24; the open tab has the
  `surface2` fill, a 6 × 36 marker bar in `accent` (radius 3) and a bold label. The other tabs have
  none of them; their marker keeps its room, transparent, so the labels line up.
- Separator 2 wide in `surface2`, 20 after the tab list; the panel 22 after it.
- Setting row: `surface` fill, radius 16, padding 28, at least 78 high, gap 10 between rows; icon 32,
  name bold, description in `textSecondary` 6 below; chevron 24 at the right of a link row.
- Each section of the panel starts with an Eyebrow title (bold, upper case, letter spacing 3,
  `accent`).
- The focus is the ring of ui-spec 6.1 (`FocusRing`, 5 px, 6 px away) around the whole row or tab.
  The list and the tab keep 11 px free around them so the ring is not clipped.
- The confirmation dialog keeps the current `AlertDialog` and the 4 px `focusRing` of the other
  dialogs.

Colour roles come from the Material colour scheme, which the theme maps from its roles
([themes.md](themes.md#how-it-works)): `surface2` = `surfaceContainerHighest`, `surface` =
`surfaceContainer`, `accent` = `primary`, `text` = `onSurface`, `textSecondary` = `onSurfaceVariant`.

## Accessibility

- The screen title « Settings » is a heading of level 1, each Eyebrow title a heading of level 2
  (read in normal case, « Devices and remote »).
- Each row is one button whose name says what Enter does: « Pair a phone » (with its description as
  hint), « Revoke Pixel 8 », « Retry », « Manage the sources ». Each tab is a button, selected when its panel
  is open.
- The result of a revocation is announced (`SemanticsService.sendAnnouncement`): the focus stays on a
  row, and a live region alone is not read by Orca ([accessibility.md](accessibility.md)).
- Every state is written in text with an icon (empty list, refusal, result).
- The theme rows are buttons « Theme <name> », the one shown announced as selected; a theme switch
  is announced « Setting applied. », and the focus and its ring stay on the row.

## Tests

`test/settings_page_test.dart`, with the `FakeClient` of `test/fake_client.dart` (its
`revokeError` makes the daemon refuse a revocation, `themes` holds the theme of each profile, and
`settingsError` and `saveSettingsError` make the daemon refuse to read or save it):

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
- the Sources tab: selected in place of « Devices and remote » once opened, its row focused, Left
  and Back back to it;
- « Manage the sources » opens the sources page, and the movies are read again when it closes;
- the text colours of the screen against their fills: 4.5:1 at least;
- « Display and themes »: the list, the theme shown selected and « Active »; Enter switches the app
  at once, announced, saved for the profile, the focus kept on the row; a refused save written and
  announced; the theme of the profile shown from the start; an unknown theme or a daemon that cannot
  answer gives the default theme; a late answer does not undo a choice; two quick choices are saved
  in order; the other rows have no selected state. Switching profile is tested in
  `profile_menu_test.dart`.

## Known limits

- The « Sources » tab stands for the administration screen of the sources (T30) until it exists.
- The measures are canvas pixels, not scaled to the screen height, and the colours are the Material
  roles listed above, like the app shell (#174, #395).
- The key hint bar of the shell says « Back: Menu » in the panel, where Back goes to the tab list.
- The built-in speech synthesis (`SPEECH=true`) does not read the settings rows.
- Checked with tests only: not yet with a real screen reader, and the contrast is computed from the
  Material scheme, not measured on a screen.
