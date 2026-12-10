# Desktop app: themes

Part of the [desktop app documentation](README.md). User story #154, tasks #387, #388 and #389; #395 for the roles in every widget.

The app has several themes and switches between them at once, without a restart; each profile keeps
its own. A theme is a data file: its format, field by field, and how to write one are in
[theme format](../design/theme-format.md). This page is how the code reads and applies it.

## Files

| File | Role |
|---|---|
| `assets/themes/<id>.json` | The theme files (`veillee`, `repere`), declared as assets in `pubspec.yaml` |
| `lib/theme.dart` | `ColorRole`, `HomeRow`, `DvlTheme`, `DvlFocus`, the `ThemeData` mapping, `ThemeCatalog`, `ThemeSelection`, `contrastPairs` and `contrast` |
| `lib/main.dart` | Loads the catalog before the first frame; `SalonApp` holds the selection and rebuilds `MaterialApp` with it |
| `lib/app_shell.dart` | Applies the theme of the active profile |
| `lib/settings_page.dart` | « Display and themes »: the list of themes ([settings](settings.md#display-and-themes)) |
| `lib/home_section.dart` | Orders and hides the home rows as the theme says |

## How it works

1. **Loading.** `main` calls `ThemeCatalog.load(rootBundle)` before `runApp`. It lists the assets
   under `assets/themes/` (`AssetManifest`), reads each file and parses it with `DvlTheme.fromJson`.
   A file that is refused is logged with its reason (`debugPrint`) and left out; the catalog cannot
   be built without the default theme (`veillee`), which is listed first. The result is
   `ThemeCatalog.shipped`, read only from then on.
2. **`DvlTheme`** is a `ThemeExtension<DvlTheme>`: the id and the name, the colour of each
   `ColorRole`, the title font and weight, the text font, the focus ring (`focus`), `hero` and the
   list of `homeRows`; it also gives the text styles (`text`) and the durations (`motion`), the same
   in every theme. A widget reads it with `DvlTheme.of(context)` and a role with
   `.color(ColorRole.accent)`: every colour of the app is read this way
   ([default theme](default-theme.md#colour-roles)). Above a tree without a theme (a test of a single
   widget) it gives the default theme.
3. **`ThemeData` mapping** (`DvlTheme.data`, ui-spec 2.3): `brightness: dark`,
   `scaffoldBackgroundColor: background`, and the colour scheme `primary`/`secondary: accent`,
   `onPrimary`/`onSecondary: onAccent`, `surface` and `surfaceContainer: surface`,
   `surfaceContainerHigh`/`Highest: surface2`, `onSurface: text`, `onSurfaceVariant: textSecondary`,
   `error: error` (`onError: background`), `outline: border`. The text font is the default family,
   and the text styles point at the TV styles of `DvlTheme.text`, in the fonts of the theme
   ([default-theme.md](default-theme.md#text-styles)). Every Material button gets the focus of the
   ring (`buttonFocus`, [default theme](default-theme.md#focus)), dialogs a `surface` box with a
   `border` edge, SnackBars `surface2`. The extension itself is in `extensions`.
4. **Selection.** `ThemeSelection` is a `ValueNotifier<DvlTheme>` over the catalog, created by
   `SalonApp`. `select(id)` shows the theme `id`, or the default one when the catalog has no such
   theme (a theme removed since). `SalonApp` rebuilds `MaterialApp` with the new `ThemeData` in place:
   the navigator, its routes and the focused element stay.
   `themeAnimationDuration` is zero, so the switch has no animation, and « Reduce animations » has
   nothing to remove.
5. **Per profile.** The daemon keeps the theme in the profile settings
   ([daemon profiles](../daemon/profiles.md#settings-of-a-profile)). `AppShell` reads it with
   `DaemonClient.profileTheme(id)` when it opens and when the active profile changes, then selects
   it; when the daemon cannot answer, the theme shown stays. An answer that comes after a theme was
   chosen in Settings is dropped (`ThemeSelection.switches`), so it never undoes that choice.
   Settings saves a choice with `saveProfileTheme(id, theme)`, a raw `PATCH` with the `theme` key
   only: the generated client would send every key, and a `null` key resets it. Saves run one after
   the other, and only the latest choice reports a refusal.
6. **Home rows.** `HomeSection` draws the rows of `DvlTheme.of(context).homeRows`, in that order;
   Up and Down and the initial focus follow the same list.

## Contrast check

`contrastPairs` lists each pair of roles the interface draws one on the other and its minimum ratio
(4.5:1 for text, 3:1 for the focus ring and borders, 7:1 for the QR code); the pairs are listed in
[theme format](../design/theme-format.md#contrast). `contrast(a, b)` is the WCAG formula.

- The loader refuses a theme that misses a pair, so a theme added later cannot lower the contrast
  of the interface. It also checks `playerText` on the veils over a picture (`scrim`, the poster veil).
- `test/theme_test.dart` reads every file of `assets/themes/`, checks that none is refused, and
  checks each pair of each file with a message that names the pair. It runs offline in
  `flutter test` and in the CI.
- The other contrast tests of the app (`settings_page_test.dart`, `daemon_gate_test.dart`,
  `poster_grid_test.dart`, `resume_dialog_test.dart`, `playback_error_view_test.dart`) use the same
  `contrast` helper, against the default theme.

## Tests

- `test/flutter_test_config.dart` loads `ThemeCatalog.shipped` from the files on disk before every
  test file, as `main` does.
- `test/theme_test.dart`: the shipped files, their contrast, the mapping, the focus ring given to the
  buttons, the row order, and a refusal with its reason for a missing role, a colour that is not hex,
  an unknown font, an unknown or repeated row, another format version, a text below 4.5:1, a
  translucent text, a wrong title weight, a missing or too thin focus ring, a ring that reaches past
  the room around a poster, a QR code too faint or inverted and a player text unreadable on its veils; a refused file
  left out, an unknown id giving the default theme.
- `test/settings_page_test.dart`, group « Display and themes »: the list and its semantics, a switch
  applied at once and saved through the fake client with the focus kept, a refused save, the saved
  theme shown from the start, an unknown theme and a daemon that cannot answer giving the default, a
  late answer that does not undo a choice, two quick choices saved in order, and no selected state on
  the other rows.
- `test/daemon_client_test.dart`: `saveProfileTheme` sends the `theme` key only.
- `test/profile_menu_test.dart`: switching profile shows the theme of the other profile.
- `test/home_section_test.dart`: a theme that reorders and hides rows; a hidden row is not read.

## Known limits

- `shortcut:` the hero of the home screen is not built: `hero` is read and kept for it.
- A change saved from another client (`profile.settings_changed` on `/ws/events`) is not applied
  until the profile is chosen again: the app does not listen to `/ws/events` yet. Today only the TV
  may change the settings.
