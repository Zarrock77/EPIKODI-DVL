# Mobile app: DVL theme

Part of the [mobile app documentation](README.md). The rules come from the
[interface specification](../design/ui-spec.md) (sections 2, 9 and 10) and the values from
[design-tokens.json](../design/design-tokens.json).

## Colours

`lib/theme/dvl_theme.dart` holds the only hex codes of the app: `veillee`, the Veillée colour roles
of the tokens (`themes.veillee.color`). `dvlTheme()` builds the `ThemeData` as ui-spec 2.3 asks:
`brightness: dark`, `scaffoldBackgroundColor: background`, and the `colorScheme` mapped as
`primary: accent`, `onPrimary: onAccent`, `surface: surface`, `onSurface: text`, `error: error`,
`outline: border` (plus `onSurfaceVariant: textSecondary` and `secondaryContainer: surface2`, so
Material widgets never fall back on their own colours).

Widgets read a role with `DvlTheme.of(context).color.accent` (a `ThemeExtension`), never a `Color`
literal. Only Veillée exists on the phone; the high-contrast theme is a TV story (#156).

## Fonts

| Family | File (`apps/mobile/assets/fonts/`) | Source | Licence |
|---|---|---|---|
| `Fraunces` | `Fraunces-Variable.ttf` (variable, axes SOFT, WONK, opsz, wght) | [google/fonts `ofl/fraunces`](https://github.com/google/fonts/tree/main/ofl/fraunces) | SIL OFL 1.1, `Fraunces-OFL.txt` |
| `AtkinsonHyperlegibleNext` | `-Regular.ttf` (400), `-Bold.ttf` (700) | [googlefonts/atkinson-hyperlegible-next `fonts/ttf`](https://github.com/googlefonts/atkinson-hyperlegible-next/tree/main/fonts/ttf) | SIL OFL 1.1, `AtkinsonHyperlegibleNext-OFL.txt` |

They are declared in `apps/mobile/pubspec.yaml` and bundled in the APK with their licence files:
nothing is downloaded at run time (offline rule). Fraunces is variable, so its titles set the
weight axis (`FontVariation.weight(600)`) as well as `fontWeight`.

## Text styles

`DvlTextStyles` gives the phone styles of the tokens (`typography.mobile`): `screenTitle` and
`largeTitle` in Fraunces 600, `cardTitle`, `body`, `bodySmall`, `label` and `buttonLarge` in
Atkinson Hyperlegible Next. The Material `TextTheme` points at them (headlines to the titles,
`body*` to body, `label*` to label), so default widgets use the DVL fonts too. Nothing is smaller
than 15 (`textMin`).

The app follows the system font size: nothing clamps `MediaQuery.textScaler`. Screens scroll, rows
wrap (the status line puts the "Connected" chip under the name when it does not fit), and a test
renders every screen at 200 % without overflow.

## Shared widgets (`lib/widgets/`)

| Widget | Look | Use |
|---|---|---|
| `DvlButton.primary` | `accent` fill, `onAccent` label, radius 14 | The one main action of a screen (Pair, Connect, Retry, Start) |
| `DvlButton.secondary` | `surface2` fill, `text` label, radius 14 | Every other action |
| `AlertBox` | `surface` box, 3 dp `error` edge, alert icon and short title in `error`, explanation in `text` | Every error (ui-spec 6.13, E03); announced as a live region |

Both buttons are at least 48 x 48 dp, show a text label and take an optional `semanticLabel` when
the visible one is not enough. Callers keep at least `DvlSizes.targetGap` (8 dp) between two
buttons. Sizes come from `DvlSizes` (side margin 20, tab bar 104, touch target 48).

The tab bar of the remote follows ui-spec 9: `menuBackground`, an `accent` pill behind the active
icon with a bold `text` label, the other tabs in `textSecondary`.

## Tests

`apps/mobile/test/accessibility_test.dart` pumps every screen on a 390 x 844 phone and checks
`androidTapTargetGuideline`, `labeledTapTargetGuideline` and `textContrastGuideline`, then the same
screens at 200 % text size; it also checks the contrast of the Veillée pairs the phone uses. What
it does not cover is in [accessibility.md](accessibility.md).
