# Style guide

Part of the [design documentation](README.md). User story #173.

The short rules that keep the interface and the documentation consistent. The full build
specification (every component, measures, states, navigation) is [ui-spec.md](ui-spec.md); the
values are in [design-tokens.json](design-tokens.json).

## 1. Logo

DVL: a D holding a play triangle, then the wordmark. Files, colours, clear space and smallest sizes
are in [logo.md](logo.md). On dark backgrounds use the « dark » files (symbol `#FF5A36`), on light
backgrounds the « bright » files (symbol `#E8431F`). The logo orange is a brand colour only: it is
never used for buttons, focus or progress.

## 2. Colours

Code only uses **roles**; the theme gives the value. Veillée is the default theme; the
high-contrast theme (user story #156) uses the Repère values.

| Role | Veillée (default) | High contrast (Repère) | Used for |
|---|---|---|---|
| `background` | `#12141C` | `#000000` | Screen background |
| `menuBackground` | `#0C0E14` | `#0E0E0E` | Left menu, phone tab bar |
| `surface` | `#1C2030` | `#161616` | Setting rows, cards, profile chip |
| `surface2` | `#2A3045` | `#2B2B2B` | Secondary buttons, active menu item, selected filter, switch off |
| `text` | `#F4F1EA` | `#FFFFFF` | Text and icons |
| `textSecondary` | `#B8B4AA` | `#D6D6D6` | Metadata, descriptions, inactive menu items, key hints |
| `accent` | `#F2B544` | `#FFD60A` | Primary button, switch on, progress, menu marker, eyebrow titles, values |
| `onAccent` | `#12141C` | `#000000` | Text and icons on the accent |
| `focus` | `#F4F1EA` | `#FFFFFF` | Focus ring |
| `border` | `#666B80` | `#8A8A8A` | Outline button, filter, switch off |
| `success` | `#7BD88F` | `#7CF29A` | « Connected », « Installed » icons and short labels |
| `warning` | `#FFB38A` | `#FFB38A` | Warnings |
| `error` | `#FF9A93` | `#FF9A93` | Errors |

### Checked contrast (Veillée)

Target WCAG 2.2 AA: text 4.5:1; large text, icons, borders and focus 3:1. Ratios from the WCAG
relative luminance formula.

| Pair | Ratio | Pair | Ratio |
|---|---|---|---|
| Text / background | 16.29 | Accent / background (eyebrow titles, values) | 10.04 |
| Text / surface 2 (worst surface) | 11.58 | Accent / surface 2 | 7.14 |
| Secondary text / background | 8.88 | On-accent text / accent (primary button) | 10.04 |
| Secondary text / surface 2 | 6.31 | Focus / background | 16.29 |
| Border / background | 3.48 | Border / surface | 3.06 |
| Error / surface | 7.93 | Success, warning / surface | 9.29 |
| White on the black 78 % badge, over a white poster | 11.73 | Logo `#FF5A36` / background | 5.92 |

The mockup still uses the old border `#5C6175` (2.99:1, fails); the value above replaces it.

### Checked contrast (Repère)

| Pair | Ratio | Pair | Ratio |
|---|---|---|---|
| Text / background | 21.00 | Accent / background | 14.88 |
| Text / surface 2 (worst surface) | 14.16 | Accent / surface 2 | 10.03 |
| Secondary text / background | 14.45 | On-accent text / accent | 14.88 |
| Secondary text / surface 2 | 9.74 | Focus / background | 21.00 |
| Border / background | 6.08 | Border / surface | 5.24 |
| Error / surface 2 | 6.94 | Success, warning / surface 2 | 10.13, 8.14 |

### Automatic check

Every theme file of the desktop app is checked against the full list of pairs (text, secondary text
and accent on the four backgrounds, on-accent on accent, status colours, focus ring and borders) by
the app when it loads the theme and by `test/theme_test.dart` (#389). The list and the rule are in
[theme format, contrast](theme-format.md#contrast). A failing pair is reported to the design owner;
never change a colour value without them.

Rules that do not depend on the values:

- colour is never the only signal: a status is written (« Vu », « 9 min restantes ») and has an icon;
- text on an image always sits on a dark veil (gradient to 82 % black) or a dark box;
- success, warning and error colours are for icons and short labels, never for long text;
- the focus ring never touches an accent fill (only 1.6:1 against it): it is always drawn 6 px away.

## 3. Fonts

| Use | Font | Weights |
|---|---|---|
| Titles (screen, section, poster titles), 22 px and more | **Fraunces** | 600 (700 on poster titles) |
| All other text: body, buttons, labels, key hints, numbers | **Atkinson Hyperlegible Next** | 400 and 700 |
| High-contrast theme | Atkinson Hyperlegible Next only | 400, 700, 800 for titles |

Both are free under the SIL Open Font License 1.1 and are bundled with the apps (no download at run
time). Atkinson Hyperlegible Next is also the fallback font, because it tells apart close letters
(I, l, 1, 0, O).

## 4. Minimum sizes

TV screens are drawn at 1920 × 1080 and read from about 3 m; sizes are pixels at 1080p and scale with
the resolution. The user can enlarge text from 100 to 150 %.

| Use | TV (1080p, 3 m) | Phone |
|---|---|---|
| Smallest text (badges, key hints, metadata) | 24 | 15 |
| Body text | 24 to 28, line height 1.35 to 1.4 | 15 to 16, line height 1.4 |
| Buttons and setting labels | 26 bold | 15 to 18 bold |
| Section title | 36 (Fraunces) | 22 to 26 |
| Screen title | 64 to 96 (Fraunces) | 26 to 36 |
| Touch target | n/a | 48 dp at least |
| Screen edges | content 96 px from the sides; key hint bar at least 43 px from the bottom | 20 dp side margins |

On a 55-inch TV, 24 px at 1080p is about 15 mm high, about 17 arc minutes at 3 m: above the usual
floor for 10-foot interfaces.

## 5. Focus

The interface is used with arrows, Enter and Back: the focus must always be visible, from 3 m.

- A ring in the `focus` colour, **5 px thick, drawn 6 px outside** the element, following its
  corners (its outer radius is the element radius + 11 px).
- Plus a change that is not colour: the focused poster or tile grows by 5 % (150 ms). With « Reduce
  animations » on, it does not grow and the ring alone shows the focus.
- Exactly one focused element per screen, and a screen always opens with the focus on its most
  likely action (« Reprendre » on the home screen).
- A selected item (active menu entry, selected filter, active tab) is shown with a different sign:
  `surface2` fill, accent marker bar or check mark. It is never shown with the ring.
- In the high-contrast theme the ring is 6 px wide and white.
