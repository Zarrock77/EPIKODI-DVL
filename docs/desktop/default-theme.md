# Desktop app: default theme

Part of the [desktop app documentation](README.md). User story #174, task #394.

How the app applies the [style guide](../design/style-guide.md) and the
[interface specification](../design/ui-spec.md) on a TV: the bundled fonts, the text styles and the
scale of the whole interface. How a theme file is read and switched is in [themes.md](themes.md).

## Files

| File | Role |
|---|---|
| `assets/fonts/` | The font files and their licences, declared in `pubspec.yaml` |
| `lib/theme.dart` | `DvlTextStyles`, given by `DvlTheme.text`, and the Material `TextTheme` that points at them |
| `lib/canvas.dart` | `TvCanvas`: the single scale of the interface |
| `lib/main.dart` | Wraps every page and dialog in `TvCanvas` (`MaterialApp.builder`) |

## Fonts

| Family | File (`apps/desktop/assets/fonts/`) | Source | Licence |
|---|---|---|---|
| `Fraunces` | `Fraunces-Variable.ttf` (variable, axes SOFT, WONK, opsz, wght) | [google/fonts `ofl/fraunces`](https://github.com/google/fonts/tree/main/ofl/fraunces) | SIL OFL 1.1, `Fraunces-OFL.txt` |
| `Atkinson Hyperlegible Next` | `-Regular.ttf` (400), `-Bold.ttf` (700) | [googlefonts/atkinson-hyperlegible-next `fonts/ttf`](https://github.com/googlefonts/atkinson-hyperlegible-next/tree/main/fonts/ttf) | SIL OFL 1.1, `AtkinsonHyperlegibleNext-OFL.txt` |

- They are the same files as the phone app ([mobile theme](../mobile/theme.md#fonts)).
- They are assets of the app, with their licence files: nothing is downloaded at run time, so the
  app looks the same offline (no `google_fonts`).
- A theme file may only name these two families (`knownFonts`,
  [theme format](../design/theme-format.md#fonts)).
- Fraunces is variable, so a title sets its weight axis (`FontVariation.weight`) as well as
  `fontWeight`.

## Text styles

`DvlTheme.of(context).text` gives the styles of ui-spec 4 (`typography.tv` in
[design-tokens.json](../design/design-tokens.json)), in the fonts of the current theme. Sizes are
canvas pixels (see [Scale](#scale)).

| Style | Font, weight, size, line height | Colour | Used for |
|---|---|---|---|
| `display` | title font, 96, 1.2 | `text` | The digits of the pairing code; the home hero later |
| `screenTitle` | title font, 64, 1.2 | `text` | Screen titles (`ScreenTitle`), detail pages, « Who is watching? », forms |
| `playerTitle` | title font, 44, 1.2 | `playerText` | The title in the player overlay |
| `dialogTitle` | title font, 36, 1.2 | `text` | Dialog titles |
| `sectionTitle` | title font, 36, 1.2 | `text` | Row titles, « Cast », empty states |
| `posterTitle` | title font 700, 24, 1.2 | `playerText` | The title on a poster, over its veil |
| `eyebrow` | text font 700, 24, letter spacing 3 | `accent` | Panel titles of Settings, written in upper case |
| `lead` | text font 400, 28, 1.35 | `text` | A synopsis |
| `body` | text font 400, 26, 1.35 | `text` | Metadata lines, inactive menu entries, sentences |
| `bodySmall` | text font 400, 24, 1.4 | `text` | Descriptions, counters, key hint actions, time left |
| `label` | text font 700, 26, 1.2 | `text` | Button labels, setting names, the active menu entry |
| `labelSmall` | text font 700, 24, 1.2 | `text` | Badges, key caps, dialog buttons, list items |
| `clock` | text font 700, 30, 1.2 | `text` | The clock of the header |
| `subtitle` | text font 700, 40, 1.3 | `playerText` | Subtitles (not drawn by the app yet) |

- The title font and weight come from the theme file (Fraunces 600 in Veillée, Atkinson Hyperlegible
  Next 800 in Repère); poster titles are 700 in every theme.
- A screen takes a style and may change its colour (`textSecondary`, `error`...), never its size:
  nothing on the TV is smaller than 24. The only computed size is the initial of an avatar, half of
  its circle (Label small in the circle of 48 of the header).
- The Material slots of `ThemeData.textTheme` point at the same styles (`display*` to the screen and
  player titles, `headline*` to `dialogTitle`, `title*` and `label*` to `label` and `labelSmall`,
  `body*` to `body` and `bodySmall`), so a Material widget (a button, a text field, a dialog) gets
  them too.

## Scale

The specification draws the interface on a 1920 × 1080 canvas and scales it to the screen height
(ui-spec 3.1). `TvCanvas` does it once, for the whole app:

- it lays its child out 1080 high, as wide as the window allows at that height (1920 on a 16:9
  screen), then scales it to the window: 720p shrinks it by a third, 4K doubles it;
- `MaterialApp.builder` puts it around the navigator, so every page, dialog and the player get it;
- inside, `MediaQuery` gives the canvas size, so no widget mixes canvas and screen pixels.

Every measure in `lib/` (`ScreenMeasures`, `PosterMeasures`, the `_Frame` of the shell, the measures
of the player...) is a canvas pixel. The player overlay had a scale of its own before this one; it
now uses the app's.

## Text size

The text sizes are already those of a TV seen from 3 m, so the app adds nothing on top of the system
text size: the 15 % that `main.dart` used to add to every text is gone. The system setting
(`MediaQuery.textScaler`) still applies, on top of the canvas scale.

At 150 % the labels of the menu wrap and the menu scrolls: each entry takes the width its padding
leaves (252), so the menu measures its height at that width.

## Tests

- `test/theme_test.dart`: each style (size, font, weight, line height, colour), the weight axis of
  Fraunces, the title font and weight of Repère, and the Material slots, none under 24.
- `test/canvas_test.dart`: the canvas size seen inside and the size on the screen at 1080p, 720p, 4K
  and in a square window; a text of 24 drawn 48 high in 4K.
- `test/app_shell_test.dart`: at 150 % text size the menu scrolls and keeps the focus ring in view.

## Known limits

- `shortcut:` the user text size of ui-spec 2.3 (100, 125 or 150 % in Settings, T20) is not built:
  only the system text size applies.
- Atkinson Hyperlegible Next has no arrow glyphs: the key caps « ← ↑ → ↓ » are drawn by a fallback
  font of the system. To check on the TV (#396).
- Two sizes of the specification are not in its type scale: the title of an alert (« Label 28 »,
  ui-spec 6.13) and the name in the profile menu (« Label 30 », 6.11). The app uses `label` (26) for
  both until the specification says which style they are.
- The fonts were checked in the Windows build (bundled, drawn in a rendering of the app shell), not
  yet on Linux nor on a TV (#396).
