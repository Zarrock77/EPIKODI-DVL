# Desktop app: default theme

Part of the [desktop app documentation](README.md). User story #174, tasks #394 and #395.

How the app applies the [style guide](../design/style-guide.md) and the
[interface specification](../design/ui-spec.md) on a TV: the bundled fonts, the text styles, the
scale of the whole interface, the colour roles, the focus ring, the motion and the logo. How a theme
file is read and switched is in [themes.md](themes.md).

## Files

| File | Role |
|---|---|
| `assets/fonts/` | The font files and their licences, declared in `pubspec.yaml` |
| `assets/logo/` | The DVL symbol and wordmark for dark backgrounds, copied from [docs/design/logo](../design/logo.md) |
| `lib/theme.dart` | `DvlTextStyles` (`DvlTheme.text`), `DvlFocus`, `DvlMotion`, `PictureShades`, and the `ThemeData` that points at them |
| `lib/focus_style.dart` | `FocusRing`, `FocusableCard` and `buttonFocus`, drawn with the theme's ring |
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
| `subtitle` | text font 700, 40, 1.3 | `playerText` | Subtitles, at the size and in the colour of the profile ([player overlay](player-overlay.md#subtitles)) |

- The title font and weight come from the theme file (Fraunces 600 in Veillée, Atkinson Hyperlegible
  Next 800 in Repère); poster titles are 700 in every theme.
- A screen takes a style and may change its colour (`textSecondary`, `error`...), never its size:
  nothing on the TV is smaller than 24. Two sizes are computed: the initial of an avatar, half of its
  circle (Label small in the circle of 48 of the header), and the subtitles, 75 to 200 % of their
  style (30 at least).
- Material draws the label above a filled text field at 75 % of its size: the theme gives it 32
  (`inputDecorationTheme`), so it shows at 24.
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
- inside, `MediaQuery` gives the canvas size, so no widget mixes canvas and screen pixels, and a pixel
  ratio that is the screen pixels of one canvas pixel (2 in 4K), so a poster image is decoded at the
  size it is shown;
- a window 0 high or wide (minimised) has no scale: the child is laid out on the 1920 × 1080 canvas and
  not drawn. It stays mounted, so the open page and the player are kept.

Every measure in `lib/` (`ScreenMeasures`, `PosterMeasures`, the `_Frame` of the shell, the measures
of the player...) is a canvas pixel. The player overlay had a scale of its own before this one; it
now uses the app's.

## Text size

The text sizes are already those of a TV seen from 3 m, so the app adds nothing on top of the system
text size: the 15 % that `main.dart` used to add to every text is gone. The system setting
(`MediaQuery.textScaler`) still applies, on top of the canvas scale.

At 150 % the labels of the menu wrap and the menu scrolls: each entry takes the width its padding
leaves (252), so the menu measures its height at that width.

## Colour roles

Every colour of `lib/` is a role of the current theme, read with
`DvlTheme.of(context).color(ColorRole.x)` (the roles are listed in
[theme format](../design/theme-format.md#colour-roles)): the background of the pages, `menuBackground`
for the left menu, `surface` and `surface2` for panels, buttons and fields, `text` and
`textSecondary`, `accent` and `onAccent`, `border`, `success`, `warning`, `error`, `scrim` under
badges, `qrModule` on `qrBackground` for the pairing code, and the `player*` roles in the player
overlay. The `ThemeData` mapping ([themes.md](themes.md#how-it-works)) gives the same roles to the
Material widgets, with a dialog theme (`surface` with a `border` edge of 2 over `background` at 70 %)
and a SnackBar theme (`surface2`, `body`, `accent` action).

Three exceptions are not roles, the same in every theme:

- `PictureShades` (`gradient` in the design tokens): the black veils of the player overlay and of a
  poster under white text, the track of a poster's progress bar, and the gradient of a poster without
  image. A theme file has no gradient.
- The player page background, `Colors.black`: the bars around a video that does not fill the screen.
  It is the only `Colors.` left in `lib/`.
- The subtitle colours and backgrounds the user chooses from (`SubtitleColor`, `SubtitleBackground`,
  `subtitle` in the design tokens): a choice of the profile, kept when the theme changes.

The detail pages draw their veils with the `background` role, so they follow the theme.

## Focus

The focus ring comes from the theme file (`focus`, [theme format](../design/theme-format.md#focus)):
`DvlTheme.focus` gives its `width`, its `gap` to the element and the `scale` of a focused poster or
card. Veillée: 5 px, 6 px away, 1.05; Repère: 6 px, 6 px away, 1.05.

- `FocusRing` draws it outside the element in the `focus` role; a list leaves `focus.extent`
  (width + gap) around its items so it is never clipped.
- `FocusableCard` and the posters grow to `focus.scale`, with an edge of the ring's width.
  `focus.reach(height)` is how far the ring of a grown element goes; a theme where it passes the 24
  left around the posters (`PosterMeasures.margin`) is refused.
- `buttonFocus(colour, width)` is the focus of a Material button: a side of the ring's width when it
  is focused. The `ThemeData` gives it to every filled, outlined, text, elevated and icon button, so a
  screen sets no focus style of its own. The player passes `playerText` instead of `focus`.
- The seek bar of the player draws its ring with the same width and gap.
- The fields of the share form have the ring too, with 6 px more at the top: their label sits across
  the edge of the field.

## Motion

`DvlTheme.motion` (`DvlMotion`, ui-spec 11, the same in every theme): 150 ms for a focused element
growing, 200 ms for a row or a grid scrolling, 200 ms for a page fading in or out, 150 ms for the player
overlay fading, and the `easeOutCubic` curve.

With [« Reduce animations »](settings.md#reduce-animations), or when the system asks for it, all of it
is instant. `ReduceAnimations` sets `MediaQuery.disableAnimations` for the whole app, and what a new
screen uses depends on what moves:

| Movement | What stops it |
|---|---|
| An animation of ours | `DvlMotion.of(context, duration)`, which gives zero |
| A page change | Nothing to do: push a `MaterialPageRoute`. Its fade is `DvlPageTransitions`, given by the theme (`pageTransitionsTheme`) |
| A dialog | `showDvlDialog` (`lib/components.dart`), never `showDialog`, which ignores `MediaQuery` |
| A loading sign | `LoadingSign('Loading the sources')` (`lib/components.dart`): an indicator that turns, or its label written |
| A snack bar | `snackBarAnimationStyle: DvlMotion.styleOf(context)` |
| The Material widgets | Nothing to do: `ReduceAnimations` gives `DvlTheme.stillData`, the same theme without the ripple, the growing edge and the tint of the buttons, and with the label of a text field always above it. It also leaves the scroll bars out, as they only fade in and out |

The text fields and the tooltips keep a few small animations: see [known-limits.md](known-limits.md#animations).

## Logo

The top of the left menu shows the DVL symbol (48 high) and wordmark (36 high), 14 apart
(ui-spec 6.3), from `assets/logo/`. A screen reader reads « DVL » once.

## Tests

- `test/theme_test.dart`: each style (size, font, weight, line height, colour), the weight axis of
  Fraunces, the title font and weight of Repère, and the Material slots, none under 24; the focus
  ring of each theme given to every Material button, the dialog and SnackBar colours; a theme refused
  without `focus`, with a width of 1 or a scale under 1; the label above a filled text field, drawn at
  24.
- `test/canvas_test.dart`: the canvas size and the pixel ratio seen inside and the size on the screen at 1080p, 720p, 4K
  and in a square window; a window 0 high or wide, which throws nothing and keeps the open page; a text
  of 24 drawn 48 high in 4K.
- `test/app_shell_test.dart`: at 150 % text size the menu scrolls and keeps the focus ring in view; the
  logo is read as « DVL ».
- `test/reduce_animations_test.dart`: with the setting, the picture drawn right after each key is the
  one of a second later, on every screen but the text fields and the player (its overlay is in
  `auto_hide_overlay_test.dart`); without it, a page fades in over 200 ms; the loading sign; the speech
  and the focus when a page or a dialog changes at once; no file of `lib/` calls `showDialog` or a
  progress indicator of Flutter directly.
- The contrast tests of the screens (`settings_page_test.dart`, `poster_grid_test.dart`,
  `resume_dialog_test.dart`...) read the roles of the default theme, and the focus tests its ring.

## Known limits

- `shortcut:` the user text size of ui-spec 2.3 (100, 125 or 150 % in Settings, T20) is not built:
  only the system text size applies.
- Atkinson Hyperlegible Next has no arrow glyphs: the key caps « ← ↑ → ↓ » are drawn by a fallback
  font of the system. To check on the TV (#396).
- Two sizes of the specification are not in its type scale: the title of an alert (« Label 28 »,
  ui-spec 6.13) and the name in the profile menu (« Label 30 », 6.11). The app uses `label` (26) for
  both until the specification says which style they are.
- The fonts were checked in the Windows build (bundled, drawn in a rendering of the app shell), not
  yet on Linux nor on a TV ([TV check](tv-check.md), #396).
- The focus of a Material button is a stroke on its edge, not a ring 6 px away like `FocusRing`:
  Material draws the side of a button on its own shape.
- `shortcut:` a poster without image has the same gradient for every item: the daemon gives no
  colour per item, and the « motif » circle of ui-spec 6.6 is not drawn.
