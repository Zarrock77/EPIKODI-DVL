# Desktop app: settings

Part of the [desktop app documentation](README.md).

The settings screen (`lib/settings_page.dart`, `SettingsPage`) is the content of the Settings entry of
the [app shell](app-shell.md). It follows the
[interface specification](../design/ui-spec.md) (6.8, screens T20 to T27): the list of sections
on the left (one tab per section), a 2 px separator, and the panel of the open section on the right.
The tabs scroll when they do not fit (large text, or the message of a stopped extension above them);
the focused tab is scrolled into view.

## Sections

There are six sections, in the order of ui-spec 7: Accessibility, Subtitles, Display and themes,
Devices and remote, Sources, then Credits. **Accessibility** (T20) is open when the screen opens, see
below: the [built-in speech](#built-in-speech-setting) and
[Reduce animations](#reduce-animations). **Devices and remote** (T26) holds:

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
  « Loading the paired phones », or these words with « Reduce animations ».
- A daemon refusal is written in text with an icon: for the list, its message and a **Retry** row; for
  a revocation, « <name> could not be revoked: <reason> », and the phone stays in the list.
- The result of a revocation (« Pixel 8 was revoked. » or the refusal) is written under the list with
  an icon (a check or an error sign), so it is not shown by colour alone.

**Sources** holds one link row, « Manage the sources » (« Add or remove a folder or a network
share. »), that opens the [sources page](sources.md). When the page closes, the shell tells Movies
and Series to read the library again (`onSourcesChanged`). The sources belong to the administration
screens (T30); the tab stands for them until those exist (`shortcut:` in `settings_page.dart`).

**Credits** (#518) holds the attribution the TMDB terms ask for (section 3), in the « Credits » kind
of section their FAQ names: one row with an approved TMDB logo and the notice of the terms, word for
word, « This product uses TMDB and the TMDB APIs but is not endorsed, certified, or otherwise
approved by TMDB. » (the `ATTRIBUTION` the daemon sends with TMDB data, [enrichment](../daemon/enrichment.md#attribution)).

- The logo is `assets/credits/tmdb-alt-short-blue.svg`, the « Alt short (blue) » of the TMDB logo
  page, its colours and proportions as TMDB gives them; where it comes from is in the
  [moodboard](../design/moodboard.md#elements-used). It is 24 high, half the DVL symbol of the menu
  (48), so it stays less prominent than the DVL logo, as the terms ask.
- Its three colours have a contrast of 6.6:1 at least on the rows of both themes (3:1 is needed for
  a graphic), so it reads on each of them.
- The row does nothing: Enter leaves the focus on it. It takes the focus all the same, so the arrows
  reach it and the screen reader reads it, as an image named « TMDB logo. » followed by the notice
  (a read-only `SettingRow`, with the logo as its `leading`).
- The notice stays on every screen that shows TMDB data, as before ([api.md](../daemon/api.md)).

## Built-in speech setting

Under the Eyebrow title « Reading and vision », one switch row (ui-spec 6.8): **Speech**, « Reads
aloud the element that gets the focus. Not with a screen reader (NVDA, Orca): both would speak. »,
off by default. Enter (or a click) turns it on or off at once, and « Setting applied. » is
announced; turned on, the speech reads the row straight away. What it reads is described in
[screen-reader-check.md](screen-reader-check.md#built-in-speech-synthesis).

The switch is the one of ui-spec 6.8: a track of 84 × 44 with its knob (a check on it when on), and
its state written at its left, « On » or « Off », so the state is never told by the knob or the
colour alone. The row is read « Speech, switch, off » with its description as the hint.

### Voice, speed and volume

While « Speech » is on, three value pickers (ui-spec 6.8, as in [Subtitles](#subtitles)) follow the
switch (#451):

| Row | Values (Left, Right) | Default |
|---|---|---|
| Voice | Automatic, then the English voices of the system, by their short name (« Zira », « David ») | Automatic |
| Speed | Very slow, Slow, Normal, Fast, Very fast | Normal |
| Volume | 10 % to 100 % by 10; « The volume of the speech alone: the films keep theirs. » | 100 % |

- **Automatic** is the English voice the app picks by itself (#446). With no English voice
  installed, it is the only choice and the row says « No English voice is installed: one can be
  added in the settings of the system. ».
- Turned off, the speech hides the three rows (decision of the product owner, 2026-12-09); they come
  back with their values when it is turned on. The focus stays on the switch both ways, and the
  arrows never reach a hidden row.
- A change applies at once and is announced with the row name and the new value (« Speed: Fast.
  Setting applied. »), read with the new voice, speed and volume. It is saved in the device file
  below; a file that cannot be written leaves the value applied until the app quits, and says so
  under the rows, announced after the value.
- The list of voices is asked from the system (`SystemVoice.englishVoices`, through
  `BuiltInSpeech.voices`) once, when the page opens with the speech on or when it is turned on: the
  rows do not wait for it, and the focus does not move when it comes. A list that cannot be read is
  an empty one. Until then, a saved voice is shown by its full name. Once the list is
  there, a saved voice that is no longer installed shows as « Automatic », the voice heard; it
  stays saved, in case it comes back.
- Each row is a slider for a screen reader: « Voice, Zira, slider », with the values Left and Right
  would give. The value of a row takes at most half of it and wraps, so a long voice name does not
  overflow at 150 % text.

The setting belongs to **this device**, not to a profile and not to the daemon (`DeviceSettings`,
`lib/device_settings.dart`): a blind person needs it before choosing a profile, and on the startup
error screen, before the daemon answers. It is a small JSON file in the user's
configuration folder: `%APPDATA%\DVL\device.json` on Windows, `$XDG_CONFIG_HOME/dvl/device.json`
(by default `~/.config/dvl/device.json`) on Linux. It is read before the first screen; a missing or
unreadable file gives the defaults. A file that cannot be written leaves the change on until the
app quits, and says so under the rows, with an icon, announced (« The setting could not be saved:
… »).

The same file keeps the voice, the speed and the volume of the speech (#450, `VoiceOptions`), and
« Reduce animations »:
`{"speech": true, "voice": "Microsoft Zira Desktop", "speed": "fast", "volume": 80, "reduceAnimations": false}`.
No `voice` is the automatic choice; `speed` is Very slow to Very fast (`verySlow`, `slow`, `normal`,
`fast`, `veryFast`), `normal` by default; `volume` is 10 to 100 by 10, 100 by default. Each value
missing or unknown gives its default and leaves the others, so the file of an older version
(`{"speech": true}`) still works. Every change writes the whole file, with the other settings as they
are: turning the speech off keeps the voice. Each save is written in one go, so quick changes (Left
held on a picker) are saved in order and never mix. How the voice options are applied is in
[screen-reader-check.md](screen-reader-check.md#built-in-speech-synthesis).

## Reduce animations

Below Speech and its voice options, a second switch row (user story #181, task #484): **Reduce animations**, « Nothing moves
in the interface: every change is instant. The controls of the player stay on screen instead of hiding
by themselves. », off by default. It is for a person whom movement makes unwell (WCAG 2.2, criterion
2.3.3). It applies at once, « Setting applied. » is announced, and it is saved on this device with the
speech, so it applies from « Who is watching? » on, whoever watches.

`ReduceAnimations` (`lib/device_settings.dart`), above every page and dialog (`MaterialApp.builder`),
sets `MediaQuery.disableAnimations` when the switch or the system asks for it. The screens read that
one value, and the theme follows it for the page changes and the Material widgets:
[default-theme.md](default-theme.md#motion) says what each movement uses.
The switch shows the choice made in DVL: when the system alone asks, the animations are off and the
switch stays « Off ».

## Subtitles

**Subtitles** (T21, user story #122, task #377) sets how the subtitles of the active profile look,
in four value pickers (ui-spec 6.8), then shows a preview:

| Row | Values (Left, Right) | Default |
|---|---|---|
| Size | 75 %, 100 %, 125 %, 150 %, 175 %, 200 % of the Subtitle style (40 px) | 100 % |
| Text colour | White, Yellow, Amber, Cream | White |
| Background | None, Translucent box (black at 78 %), Opaque box | Translucent box |
| Delay | -5 s to +5 s by 0.1 s; « Later » shows the subtitles after the speech | 0 s |

- The colours are the list the product owner chose on 2026-12-05 among the colours of the tokens
  (`subtitle` in [design-tokens.json](../design/design-tokens.json)); every one has a contrast of 4.5:1
  at least on both boxes.
- A change applies at once: the preview and any video played next use it, « Size: 125 %. Setting
  applied. » is read out, and the style is saved for the active profile (`saveSubtitleStyle`, `PATCH
  /profiles/{id}/settings` with the four `subtitle_*` keys). Saves run one after the other, as for
  the themes.
- When the daemon refuses the save, « The subtitle style could not be saved: <reason> » is written
  under the rows with an error icon and read out; the style stays applied until the app starts again.
- **Preview**: « The subtitles will look like this. », drawn by `SubtitleBox`, as the player draws the
  subtitles (see [player-overlay.md](player-overlay.md#subtitles)).
- The style of a profile is loaded when the app shell opens and when another profile is chosen, like
  the theme (`AppShell`, `DaemonClient.subtitleStyle`). A value the daemon keeps that this screen
  does not offer is shown as the nearest one; a daemon that cannot answer gives the default style.
- The delay set here is where each video starts; the [track panel](track-panel.md#subtitle-delay)
  changes it for the video that plays only.

## Display and themes

**Display and themes** (T22, user story #154, task #388) lists the themes of the app by name, one
row each, the default theme first ([themes.md](themes.md)):

- The theme shown has a check icon and « Active » at the right, and is announced as selected: it is
  not shown by colour alone. Each row is a button named « Theme <name>, 1 of 2 ».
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

The other sections of T20 to T27 (playback, profile, system) come with their own user stories; each one
adds a tab and its panel. The parental control (T25) has no tab: a child profile, its maximum rating
and its code are set in the profile form ([profiles.md](profiles.md#the-profile-form)). A child changes
the theme and the subtitles of its own profile here without the code.

## Keys

| Where the focus is | Key | Effect |
|---|---|---|
| Opening Settings | Enter on the menu entry | The focus goes to the first row of the panel (« Speech »), as the specification asks (7, T20 to T27). |
| Panel | Up, Down | Previous or next row. |
| Panel | Left | To the open tab (not the tab nearest to the row); on a value picker, see below. |
| Value picker (Subtitles, speech) | Left, Right | The previous or next value; the focus stays on the row. At either end nothing happens. |
| Panel | Enter | Runs the row: opens the pairing dialog, the confirmation of a revocation, or the sources page, or shows a theme. |
| Panel | Back | To the open tab. |
| Tab list | Up, Down | Previous or next tab. |
| Tab list | Enter | Opens the panel of the tab and goes to its first row (« Speech », « Size », « Pair a phone », « Manage the sources », the TMDB credit), or to the theme shown. |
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

Measures of ui-spec 6.8, as named constants at the top of `settings_page.dart` and, for the setting
row shared with the [extension pages](extensions.md), of `setting_row.dart` (canvas pixels):

- Tab 360 wide, at least 59 high, radius 16, icon 28, gap 16, padding 24; the open tab has the
  `surface2` fill, a 6 × 36 marker bar in `accent` (radius 3) and a bold label. The other tabs have
  none of them; their marker keeps its room, transparent, so the labels line up.
- Separator 2 wide in `surface2`, 20 after the tab list; the panel 22 after it.
- Setting row: `surface` fill, radius 16, padding 28, at least 78 high, gap 10 between rows; icon 32,
  name bold, description in `textSecondary` 6 below; chevron 24 at the right of a link row. The
  credit row has the TMDB logo, 24 high, in the place of the icon.
- Value picker (ui-spec 6.8, `ValuePicker` in `lib/components.dart`): « ‹ 125 % › » at the right of
  the row, chevrons 24 in `text`, the value bold in `accent`, gap 16. The chevron of an end is left
  out, its room kept. A click on a chevron changes the value. The picker takes at most half the row:
  a longer value (an extension's choice at a large text size) wraps between its chevrons.
- Each section of the panel starts with an Eyebrow title (bold, upper case, letter spacing 3,
  `accent`).
- The focus is the ring of ui-spec 6.1 (`FocusRing`, 5 px, 6 px away) around the whole row or tab.
  The list and the tab keep 11 px free around them so the ring is not clipped.
- The confirmation dialog is an `AlertDialog` with the dialog theme of the app (`surface`, `border`
  edge) and the focus of the ring on its buttons.

The colours are the roles of the current theme, read with `DvlTheme.of(context)`
([default theme](default-theme.md#colour-roles)).

## Accessibility

- The screen title « Settings » is a heading of level 1, each Eyebrow title a heading of level 2
  (read in normal case, « Devices and remote »).
- Each row is one button whose name says what Enter does: « Pair a phone » (with its description as
  hint), « Revoke Pixel 8, 1 of 2 » (a phone row says its place in the list), « Retry », « Manage
  the sources »; « Speech » and « Reduce animations » are switches with their toggled state. Each tab is a button, selected when its panel
  is open. The credit row is no button: an image named « TMDB logo. » and the notice.
- The result of a revocation is announced (`announce`): the focus stays on a
  row, and a live region alone is not read by Orca ([accessibility.md](accessibility.md)).
- Every state is written in text with an icon (empty list, refusal, result).
- The theme rows are buttons « Theme <name>, 1 of 2 », the one shown announced as selected; a theme switch
  is announced « Setting applied. », and the focus and its ring stay on the row.
- Each value picker is one adjustable node (a slider for the screen reader) named by its row
  (« Size »), with its value and the values Left and Right would give (« 125 % », « 75 % »), and the
  increase and decrease actions; the delay is spoken in words (« 0.3 seconds later », « No delay »).
  A change is announced with the row name, the new value and « Setting applied. ».

## Tests

`test/settings_page_test.dart`, with the `FakeClient` of `test/fake_client.dart` (its
`revokeError` makes the daemon refuse a revocation, `themes` holds the theme of each profile, and
`settingsError` and `saveSettingsError` make the daemon refuse to read or save it):

- « Accessibility » opens first, its Speech switch off, read « Speech » with its toggled state and
  its hint, « Off » written; Enter turns it on (« On », announced « Setting applied. ») and off;
- « Reduce animations »: a switch below Speech, off by default, that stops the animations of the app
  at once and allows them again; on from the last run, it applies on « Who is watching? »; the setting
  of the system alone stops them too. `device_settings_test.dart` checks the file: read again after a
  restart, the other setting kept, a file of an older version;
- turned on, the speech reads the switch at once; turned off, it is silent;
- the voice, the speed and the volume, with a fake list of voices: shown only while the speech is
  on, hidden and shown again with their values, the focus kept on the switch; Left and Right change
  each one, saved, and the sentence heard with the new values; an empty list; a list that comes
  late or that cannot be read; a saved voice no longer installed; a save that fails; a long voice name at 150 % text;
- a setting that cannot be saved (Speech, « Reduce animations ») is written and announced, and still
  applies;
- the list, each row named « Revoke <name> » with its position, the focus on « Pair a phone » once
  its tab is open;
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
- « Credits »: reached with the arrows, the credit row focused and read as an image with the notice
  (`expectReadableFocus`), Enter changes nothing, Left goes back to the tab; the TMDB logo lower than
  the DVL symbol of the menu; the colours of the logo at 3:1 at least on the rows of every theme file;
- the text colours of the screen against their fills: 4.5:1 at least;
- every element a screen reader can reach is readable (`expectReadableFocus`,
  [accessibility.md](accessibility.md#checked-by-the-tests)): the panels, the refused saves of
  the theme and of the subtitles, the revoke confirmation, a refused revocation, the pairing dialog,
  and a refused list with Retry;
- the speech names the confirmation by its title, then reads the row the focus comes back to;
- « Display and themes »: the list, the theme shown selected and « Active »; Enter switches the app
  at once, announced, saved for the profile, the focus kept on the row; a refused save written and
  announced; the theme of the profile shown from the start; an unknown theme or a daemon that cannot
  answer gives the default theme; a late answer does not undo a choice; two quick choices are saved
  in order; the other rows have no selected state. Switching profile is tested in
  `profile_menu_test.dart`.
- « Subtitles »: the four pickers with the values of the profile, their semantics and the first
  focus; Left and Right change a value at once, announced, saved through the fake client
  (`subtitleStyles`), the focus kept and the preview redrawn; a value that stops at its end; the
  outline with no background; a refused save written and announced; the saved style shown from the
  start, and the default one when the daemon cannot answer. `app_shell_test.dart` checks the style
  of each profile and an answer that comes after a choice; `subtitle_style_test.dart` the reading of
  the daemon values, the delays and the contrast of each colour.

## Known limits

- The « Sources » tab stands for the administration screen of the sources (T30) until it exists.
- The key hint bar of the shell says « Back: Menu » in the panel, where Back goes to the tab list.
- Checked with tests only: not yet with a real screen reader, and the contrast is computed from the
  Material scheme, not measured on a screen.
