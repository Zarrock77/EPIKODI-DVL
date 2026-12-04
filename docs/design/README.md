# Design

## Purpose

The product identity of **DVL** and the visual rules of its interface. The reference mockup is the
Penpot file « Design »: the page « Prototype · Veillée · nouveau » (every screen of the default
theme, with states, focus demo and accessibility annotations) and the page « Système de design »
(colours, components and text styles of each theme). Anything not written in these pages follows the
mockup.

## Pages

| Page | Task | Content |
|---|---|---|
| [art-direction.md](art-direction.md) | #169 | The directions drawn in Penpot and the one chosen: Veillée |
| [moodboard.md](moodboard.md) | #168 | Reference images, origin and licence of every visual element, AI declaration |
| [naming.md](naming.md) | #170, #171 | The name DVL and the check for close existing brands |
| [logo.md](logo.md) | #172 | The DVL logo, its variants, the app icon and how to use them |
| [style-guide.md](style-guide.md) | #173 | The 2-page style guide: logo, colours with checked contrast, fonts, sizes at 3 m, focus |
| [theme-format.md](theme-format.md) | #154, #155 | The theme file format, field by field, the checks and the contrast rules, how to write a new theme, an example |
| [ui-spec.md](ui-spec.md) | #173, #174 | The full build specification of the interface, precise enough for a developer or an AI agent: tokens, layout, every component, focus and navigation, accessibility rules |
| [design-tokens.json](design-tokens.json) | #173 | The values of the themes, read by the apps |

## Files

| Path | Content |
|---|---|
| `logo/*.svg` | The final logo files (symbol, wordmark, full logo, app icon), each for light and dark backgrounds |
| `logo/png/`, `logo/android/` | The app icon exported to PNG and ICO |
| `images/` | Screens exported from the Penpot mockup, used by the moodboard and the specification |

## Known limits

- The mockup still shows the theme name « Veillée » with a placeholder square where the logo goes.
  The interface uses the DVL logo there (see [logo.md](logo.md)).
- The list of fixes still to make in the mockup is at the end of [ui-spec.md](ui-spec.md#13-mockup-fixes-still-to-make).
