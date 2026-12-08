# Theme format: writing a theme

Part of the [design documentation](README.md). User story #154, tasks #387 and #155; focus field: #395.

A DVL theme is a **data file**, not code: one JSON file that gives the colours, the fonts, the focus
ring and the layout of the home screen. The desktop app reads every theme file when it starts, and the user
switches between them in Settings, « Display and themes », without a restart. This page is for
whoever writes a new theme. How the app reads it is in [desktop themes](../desktop/themes.md).

## Where the files are

`apps/desktop/assets/themes/<id>.json`, one file per theme. The app ships two:

| File | Name | What it is |
|---|---|---|
| `veillee.json` | Veillée | The default theme: ink blue, cream and amber ([art direction](art-direction.md)) |
| `repere.json` | High contrast (Repère) | The high-contrast colour theme: black, white and yellow |

Both are taken from `themes` in [design-tokens.json](design-tokens.json), value for value. The full
high-contrast theme (its own layout and sizes) is #156.

## Fields

Every field is required. A file with a missing or wrong field is refused (see [Checks](#checks)).

| Field | Type | Rule |
|---|---|---|
| `format` | integer | The version of this format: `1`. A file of another version is refused. |
| `id` | string | The file name without `.json`. It is what the daemon saves in the profile settings (`theme`), so never rename the file of a shipped theme. |
| `name` | string | The name shown in the list of themes and read by the screen reader. English, sentence case; the name of a theme (Veillée, Repère) stays as it is. |
| `color` | object | The 19 colour roles below, all of them. |
| `font.title.family` | string | Font of the titles (screen, section, dialog titles). |
| `font.title.weight` | integer | Weight of the titles: 100 to 900, a multiple of 100. |
| `font.text.family` | string | Font of everything else. |
| `focus.width` | number | Stroke of the focus ring, 2 at least (ui-spec 6.1). |
| `focus.offset` | number | Gap between the element and the ring, 0 at least. |
| `focus.scale` | number | Size of a focused poster or card, 1 at least (1.05: 5 % bigger). The three values together have a maximum: see [Focus](#focus). |
| `home.hero` | boolean | Whether the home screen shows the hero (ui-spec 6.10). |
| `home.rows` | array of strings | The rows of the home screen, from top to bottom. A row not listed is hidden. Each row at most once. |

### Colour roles

The roles are those of [ui-spec 2.1](ui-spec.md#21-colour-roles-veillee-default). Write each value as
`#RRGGBB`, or `#RRGGBBAA` for a translucent colour, in upper case, as in `design-tokens.json`.

| Role | Used for |
|---|---|
| `background` | Screen background, dark veils |
| `menuBackground` | Left menu |
| `surface` | Setting rows, dialogs, cards |
| `surface2` | Secondary buttons, active menu item, selected chip, separators, progress track |
| `text` | Main text and icons |
| `textSecondary` | Metadata, descriptions, inactive labels |
| `accent` | Primary button, switch on, progress fill, active marker, eyebrow titles, setting values |
| `onAccent` | Text and icons on `accent` |
| `focus` | Focus ring |
| `border` | Outline button, unselected chip, switch off, dialog edge |
| `success`, `warning`, `error` | Status icons and short labels |
| `scrim` | Badges on posters, subtitle box (translucent) |
| `playerText`, `playerControl`, `playerTrack` | Player overlay, always over the player veils |
| `qrModule`, `qrBackground` | Pairing QR code: keep dark modules on a light square |

The roles of the contrast pairs (below) and `playerText` must be opaque, `#RRGGBB`: the luminance ignores alpha, so a
translucent text would pass the check and be drawn fainter. A theme where one of them has an alpha is
refused.

### Fonts

Only the fonts the app bundles: `Fraunces` and `Atkinson Hyperlegible Next` ([style guide,
fonts](style-guide.md#3-fonts)). Another family is refused: a font downloaded at run time would not
work offline. The app bundles their files ([desktop default theme](../desktop/default-theme.md#fonts)):
Fraunces at every weight (variable font), Atkinson Hyperlegible Next at 400 and 700 only, so a title
weight of 800 is drawn with the 700 file.

### Focus

The ring of [ui-spec 6.1](ui-spec.md#61-focus-ring), drawn in the `focus` colour (the player draws it in
`playerText`). Take the values from `themes.<id>.focus` in `design-tokens.json`: Veillée has a 5 px
ring 6 px away, Repère a 6 px one. A width under 2 (WCAG 2.4.13) and a scale under 1 (the focused
element would shrink) are refused.

The grids and the rows leave 24 px around their posters, so the ring of a focused poster may not reach
further: `(132 + width + offset) × scale − 132` must be 24 at most (132 is half the height of a grid
poster). Veillée reaches 18.2 and Repère 19.2; a scale of 1.1 with the ring of Veillée reaches 25.3 and
is refused. How the app draws it is in [desktop default theme](../desktop/default-theme.md#focus).

### Home rows

| Id | Row |
|---|---|
| `resume` | « Continue watching » |
| `recent` | « Recently added » |
| `movies` | Movies |
| `series` | Series |
| `music` | Music |
| `podcasts` | Podcasts |
| `extensions` | The Extensions row, with its entry to the Extensions section |

The first listed row that has something to focus takes the focus when the home screen opens, and Up
and Down follow the order of the list. Only the listed rows are read from the daemon.

The [slot of the extension widgets](../desktop/home-screen.md#the-widget-slot) is not a row: no theme
moves or hides it, and hiding `extensions` does not hide the widgets. It always sits right after
« Recently added », wherever the theme puts that row; when the theme hides `recent`, the slot comes
first, above the rows. The slot is not drawn yet (#153), which will follow this rule. See [desktop home screen](../desktop/home-screen.md).

## Checks

The app refuses a theme file, writes the reason in its log (« Theme assets/themes/x.json refused:
... ») and leaves it out of the list, when:

- it is not valid JSON, or `format` is not `1`;
- a field is missing or has the wrong type, or `id` is not the file name;
- a colour is not `#RRGGBB` or `#RRGGBBAA`, or a role of the contrast pairs or
  `playerText` is not opaque;
- a font is not one of the bundled fonts, or the title weight is out of range;
- the focus ring is thinner than 2, has a negative offset or a scale under 1, or reaches more than 24
  outside a focused poster;
- a home row is unknown or listed twice;
- a pair of colours misses its contrast (below), or `qrModule` is lighter than `qrBackground`.

A profile whose theme is refused or removed gets the default theme, Veillée. Veillée itself must
always load: the app does not start without it.

### Contrast

Every pair the interface draws one on the other must reach the WCAG 2.2 AA ratio
([ui-spec 10](ui-spec.md#10-accessibility-rules)). The list is `contrastPairs` in
`apps/desktop/lib/theme.dart`, the only place it is kept; the loader and the tests both use it.

| Foreground | On | Minimum |
|---|---|---|
| `text`, `textSecondary`, `accent` | `background`, `surface`, `surface2`, `menuBackground` | 4.5:1 |
| `onAccent` | `accent` | 4.5:1 |
| `error`, `success`, `warning` | `background`, `surface`, `surface2` | 4.5:1 |
| `focus` | `background`, `surface`, `surface2`, `menuBackground` | 3:1 |
| `border` | `background`, `surface`, `menuBackground` | 3:1 |
| `qrModule` | `qrBackground` | 7:1 |

`playerText` is drawn over pictures, on a translucent veil, so it is not in that list: the loader
checks it at 4.5:1 on `scrim` and on the black veil of the posters, each laid over a white then a black
picture. `playerControl` and `playerTrack` are not checked.

The ratios of the shipped themes are in the [style guide](style-guide.md#checked-contrast-veillee).

## Write a new theme

1. Copy `veillee.json` to `apps/desktop/assets/themes/<id>.json`, with an id in lower case without
   spaces, and set `id` and `name`.
2. Change the colours. Take them from the design file and add them to the tokens first: the
   interface never invents a colour ([ui-spec 0](ui-spec.md#0-rules-for-whoever-builds-from-this-page)).
3. Choose the fonts and the home rows.
4. Add the id to `THEMES` in `daemon/mediad/api/profiles.py`, so that a profile can save it, and
   regenerate the API client (`uv run python scripts/generate_api_client.py`).
5. Check it: from `apps/desktop`, `flutter test test/theme_test.dart`. The test reads every file of
   the folder, so it checks the new one with no change: it fails on a refused file and names each pair
   below its ratio.
6. Run the app and choose the theme in Settings, « Display and themes ».

## Example

```json
{
  "format": 1,
  "id": "repere",
  "name": "High contrast (Repère)",
  "color": {
    "background": "#000000",
    "menuBackground": "#0E0E0E",
    "surface": "#161616",
    "surface2": "#2B2B2B",
    "text": "#FFFFFF",
    "textSecondary": "#D6D6D6",
    "accent": "#FFD60A",
    "onAccent": "#000000",
    "focus": "#FFFFFF",
    "border": "#8A8A8A",
    "success": "#7CF29A",
    "warning": "#FFB38A",
    "error": "#FF9A93",
    "scrim": "#000000E6",
    "playerText": "#FFFFFF",
    "playerControl": "#FFFFFF40",
    "playerTrack": "#FFFFFF66",
    "qrModule": "#000000",
    "qrBackground": "#FFFFFF"
  },
  "font": {
    "title": { "family": "Atkinson Hyperlegible Next", "weight": 800 },
    "text": { "family": "Atkinson Hyperlegible Next" }
  },
  "focus": { "width": 6, "offset": 6, "scale": 1.05 },
  "home": {
    "hero": true,
    "rows": ["resume", "recent", "movies", "series", "music", "podcasts", "extensions"]
  }
}
```

## Known limits

- `shortcut:` the theme list of the daemon is fixed (`THEMES`); a theme shipped by an extension
  (epic #149) will need a way to register its id.
- `shortcut:` the hero is not built yet: `home.hero` is read and kept, and the hero will follow it.
- Sizes, radii and motion are the same in every theme (ui-spec 3, 11); a theme only changes colours,
  fonts, the focus ring and the home rows.
