# Desktop app: TV check of the default theme

Part of the [desktop app documentation](README.md). User story #174, task #396.

Question: is the default theme (Veillée, [default-theme.md](default-theme.md)) usable from a sofa?
Contrast ratios and sizes are tested in code; this check is about what a person sees on a TV, or on a
large screen, from 3 m.

**Status: not done yet.** The protocol is below; the member who runs it fills in the setup, the
results and the problems, then closes #396.

## Already checked without a TV

- Every text style is 24 canvas pixels or more (`test/theme_test.dart`), and the canvas scales the
  whole interface to the screen height: 24 at 1080p is drawn 48 high in 4K (`test/canvas_test.dart`).
- Every pair of colour roles reaches its ratio, 4.5:1 for text and 3:1 for the focus ring and borders
  (`test/theme_test.dart`, [theme format](../design/theme-format.md#contrast)).
- The home screen and the player overlay were rendered at 1920 × 1080 with the bundled fonts, and
  looked as the [interface specification](../design/ui-spec.md) draws them.

## Setup

To fill in:

- Date, member.
- TV or screen: brand and model, size, resolution (1080p, 4K), picture mode, overscan setting
  (« Just scan », « Screen fit » or similar, on or off).
- Distance from the screen.
- Computer, OS, build (`flutter run -d windows` or the installer), theme (Veillée).
- Library: the full demo library (`uv run python scripts/install_demo_library.py`, without
  `--reduced`) served by `uv run python scripts/demo_webdav.py`, so the player has a real video
  ([run-and-test.md](run-and-test.md)).

## Protocol

Drive the app with the keyboard only (arrows, Enter, Escape), as a remote would. Run it once with the
TV's overscan off, once with it on if the TV has the setting, and in 4K if possible.

| # | Screen | How to reach it |
|---|---|---|
| 1 | « Who is watching? » | Start the app |
| 2 | Home | Enter on a profile |
| 3 | A grid | Menu, Movies |
| 4 | A film page | Enter on a poster of the grid |
| 5 | The player overlay | « Play » on the film page, then any key to show the overlay |
| 6 | Settings | Escape back to the menu, Settings |
| 7 | The pairing dialog | Settings, « Devices and remote », « Pair a phone » |

On each screen, from the sofa:

- **Focus**: is the focused element found at once, without moving it?
- **Text**: is every text readable, the smallest included (key hints, badges, counters, times)?
- **Margins**: with overscan on, does everything stay on the screen? The content keeps 96 px from
  the sides, the logo and the menu icons start at 48 to 52 px (ui-spec 3).
- **Colours**: in the TV's picture mode, do the colours keep their meaning: the amber accent, the
  ring against the dark backgrounds, the error and success colours (always next to an icon or a
  word)?

Also look at:

- the key caps « ← ↑ → ↓ » of the key hint bar: the text font has no arrows, so a system font draws
  them ([default-theme.md](default-theme.md#known-limits));
- the focus of the Material buttons (dialogs, forms, the player), a stroke on their edge, next to
  the ring 6 px away of the menu, the posters and the settings rows;
- the pairing QR code, read by the phone app from the sofa;
- « Subtitles and audio » in the player, and the subtitles themselves, with the overlay shown (its
  veil dims them) and hidden;
- Settings, « Subtitles »: the preview at 200 %, cut at the bottom of the screen;
- the network share form (Settings, « Sources », add a share): the labels of its fields.

## Results

To fill in, one row per screen: « yes », or what is wrong.

| # | Screen | Focus found at once | Text readable | Inside the margins | Colours in the picture mode |
|---|---|---|---|---|---|
| 1 | « Who is watching? » | | | | |
| 2 | Home | | | | |
| 3 | A grid | | | | |
| 4 | A film page | | | | |
| 5 | The player overlay | | | | |
| 6 | Settings | | | | |
| 7 | The pairing dialog | | | | |

## Problems found

To fill in. A small problem (a size, a colour role, a gap) is fixed in the theme code
([default-theme.md](default-theme.md)); any other one gets an issue, linked here.

## Known limits

- The overscan setting of ui-spec 3 (« Ajuster aux bords de l'écran », an inset of up to 5 %) is not
  built: if the TV crops the edges and cannot turn it off, that is a problem to file.
- Photos of the screen are welcome, with free content only (the demo library).
