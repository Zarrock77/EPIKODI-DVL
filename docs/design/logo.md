# Logo

Part of the [design documentation](README.md). Task #172 of user story #167.

## The logo

The symbol is a capital **D** whose bowl holds a **play triangle** cut out of it: the first letter of
the name and the universal sign for « play ». Next to it, the wordmark **DVL** in capitals, as tall as
the symbol.

| Light backgrounds | Dark backgrounds |
|---|---|
| ![DVL logo for light backgrounds](logo/dvl-logo-bright.svg) | ![DVL logo for dark backgrounds](logo/dvl-logo-dark.svg) |

## Files

All in [`logo/`](https://github.com/comelemasnedechermont/EPIKODI-DVL/tree/dev/docs/design/logo).
« bright » files are for light backgrounds, « dark » files for dark backgrounds.

| File | Content | Use |
|---|---|---|
| `dvl-logo-bright.svg`, `dvl-logo-dark.svg` | Symbol + wordmark, 451 × 120 | Splash screen, about page, documentation, installers |
| `dvl-symbole-bright.svg`, `dvl-symbole-dark.svg` | Symbol alone, 100 × 120 | Top of the TV menu, small places, favicon source |
| `dvl-texte-bright.svg`, `dvl-texte-dark.svg` | Wordmark alone | Where the symbol is already shown next to it |
| `dvl-icone-app-dark.svg`, `dvl-icone-app-bright.svg` | App icon, 1024 × 1024, rounded corners (radius 230) | Desktop app, web, store listings |
| `dvl-icone-app-dark-carre.svg`, `dvl-icone-app-bright-carre.svg` | App icon with square corners | Sources for platforms that apply their own mask (Android adaptive icon, Windows tiles) |
| `png/icon-dark-16.png` to `png/icon-dark-1024.png` | Dark app icon at 16, 24, 32, 48, 64, 128, 256, 512 and 1024 px | Desktop icon (Windows, Linux) |
| `png/icon-bright-180.png`, `-192`, `-512` | Bright app icon | Apple touch icon and web manifest, if ever needed |
| `png/dvl.ico` | Dark icon, 16 to 256 px in one file | Windows executable and installer |
| `android/mipmap-*-ic_launcher.png` | Square dark icon at 48, 72, 96, 144 and 192 px | Android legacy launcher icon of the phone app |

The PNG and ICO files are exported from the SVG files (headless Chromium at the exact size, then
Pillow for the ICO). Export again from the SVG after any change; never edit a PNG by hand.

## Colours

| Variant | Symbol | Wordmark | Background it is made for |
|---|---|---|---|
| Dark (default, Veillée theme) | DVL orange `#FF5A36` | `#F2F3F5` | `#0B0C10` to `#1C2030` (the Veillée backgrounds) |
| Bright | DVL red-orange `#E8431F` | `#0B0C10` | White and light backgrounds |
| App icon, dark | `#FF5A36` | none | Tile `#0B0C10` |
| App icon, bright | `#FFFFFF` | none | Tile `#E8431F` |

Checked contrast (WCAG relative luminance; a logo needs 3:1 as a graphic):

| Pair | Ratio |
|---|---|
| `#FF5A36` on the Veillée background `#12141C` | 5.92 |
| `#FF5A36` on the Veillée menu `#0C0E14` | 6.22 |
| `#FF5A36` on the Veillée surface `#1C2030` | 5.21 |
| `#FF5A36` on the dark tile `#0B0C10` | 6.30 |
| `#E8431F` on white | 4.00 |
| White on the bright tile `#E8431F` | 4.00 |
| `#F2F3F5` wordmark on `#0C0E14` | 17.38 |

The logo colours are **brand colours, not interface colours**: buttons, focus, progress bars and
selected items use the theme accent (amber `#F2B544` in Veillée), never the DVL orange. This keeps a
single accent per screen and the contrast checked in the [style guide](style-guide.md).

## Rules of use

- **Clear space**: at least half the symbol width (50 units of the 100 × 120 symbol) free on every
  side.
- **Smallest size**: symbol 48 px high on the TV, 24 dp on the phone; full logo 32 px high. Under
  that, use the symbol alone. The 16 px favicon uses the app icon, where the symbol is larger.
- **On the TV menu** (Veillée): `dvl-symbole-dark.svg` 48 px high at the top of the menu, followed by
  the wordmark, in place of the « Veillée » placeholder of the mockup. The link goes to the home
  screen; its accessible name is « DVL, accueil ».
- **Accessible name**: every SVG carries `<title>DVL</title>`. In Flutter, wrap the picture in
  `Semantics(label: 'DVL', image: true)`; when it sits next to the visible name, exclude it from
  semantics instead, so the name is not read twice.
- **Do not**: stretch or rotate it, change the colours outside the table above, add a shadow, a
  gradient or an outline, put it on a busy image without a solid or veiled background, rebuild the
  wordmark with another font, or make it look like a cone or VLC's striped orange (see
  [naming.md](naming.md#check-for-close-brands-171)).

## Origin

| Item | Value |
|---|---|
| Delivered by | Stanislas, 16 November 2026 (folder `dvl-logo-svg`) |
| Drawn by, with which tool | _To complete by the group_ (person, software, and whether an AI tool helped) |
| Wordmark font | _To complete_: the letters are stored as outlines; record the font family and its licence (an SIL OFL font is fine) |
| Licence | Project's own |

The earlier logo drafts (beaver symbol, `docs/design/logo` work of 9 November 2026) are dropped.
