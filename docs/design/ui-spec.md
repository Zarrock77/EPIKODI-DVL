# Interface specification

Part of the [design documentation](README.md). User stories #173 (style guide) and #174 (default
theme for television).

This page is the **build specification of the DVL interface**: what every element looks like, how it
is measured, how it behaves with the remote and with a screen reader. It is written to be followed
literally by a developer or by an AI agent. The short version for people is the
[style guide](style-guide.md); the values are in [design-tokens.json](design-tokens.json).

## 0. Rules for whoever builds from this page

1. **Precedence**: this page, then [design-tokens.json](design-tokens.json), then the Penpot mockup
   (file « Design », page « Prototype · Veillée · nouveau »). Where they disagree, this page wins and
   the mockup is the one to fix (see [section 13](#13-mockup-fixes-still-to-make)).
2. **Never invent a value.** Every colour, size, radius, duration and font comes from the tokens. A
   value that is missing is asked for, not guessed; do not « improve » the palette.
3. **Roles, not hex codes, in code.** Widgets read `DvlTheme.of(context).color.accent`, never
   `Color(0xFFF2B544)`. Only the theme definition holds hex codes. This is what makes the second
   theme (high contrast, #156) and the hot-swappable themes (#154) work.
4. **Accessibility is part of the component**, not a later pass: a widget is not done until its
   focus, `Semantics` and contrast rules below are met (see [section 10](#10-accessibility-rules)).
5. **Interface language**: English, sentence case, `·` (middle dot with spaces) between metadata,
   the short forms « min », « s ». The Penpot mockup and the screen names, labels and announcements
   quoted in this specification are in French: the app shows their English equivalent (« Accueil »
   is Home, « Réglages » is Settings, « Qui regarde ? » is Who is watching?). Theme names (Veillée,
   Repère) and titles of media stay as they are. Decided by the group on 2026-12-09 (#446). Two
   texts are not plain translations:
   - the « En cours » badge is « Started »: « In progress » does not fit a poster at the size of
     6.6; the spoken label says « in progress »;
   - the TMDB credit is the notice the daemon gives, word for word: « This product uses TMDB and
     the TMDB APIs but is not endorsed, certified, or otherwise approved by TMDB. », the notice of the
     TMDB terms (section 3), chosen over the shorter one of their FAQ on 2026-12-22 (#518).
6. Never write « Kodi » or « Epitech » anywhere in the interface. The product name is **DVL**.

## 1. Principles

- **10-foot interface first.** The TV app is read from 3 m and driven with arrows, Enter, Back and
  Menu. Nothing needs a mouse, nothing needs a pointer hover.
- **One clear action per screen**, with the focus already on it when the screen opens.
- **Calm, warm, dark.** The content (posters, backdrops) brings the colour; the chrome stays ink blue
  and cream with one amber accent.
- **Always know where you are**: fixed left menu with the active entry marked, screen title,
  visible focus ring, key hint bar at the bottom.
- **Nothing depends on colour alone, sound alone or time alone.**

## 2. Tokens and theme code

### 2.1 Colour roles (Veillée, default)

| Role | Hex | Typical use |
|---|---|---|
| `background` | `#12141C` | Screen background, dark veils |
| `menuBackground` | `#0C0E14` | Left menu, phone tab bar |
| `surface` | `#1C2030` | Setting rows, dialogs, profile chip, cards, phone buttons |
| `surface2` | `#2A3045` | Secondary buttons, active menu item, selected chip, active tab, switch track off, separators, progress track |
| `text` | `#F4F1EA` | Main text and icons |
| `textSecondary` | `#B8B4AA` | Metadata, descriptions, inactive menu labels, key hint actions and key cap borders |
| `accent` | `#F2B544` | Primary button, switch on, progress fill, active menu marker, avatar, eyebrow titles, setting values |
| `onAccent` | `#12141C` | Text and icons on `accent` |
| `focus` | `#F4F1EA` | Focus ring |
| `border` | `#666B80` | Outline button, unselected chip, switch off, dialog edge |
| `success` / `warning` / `error` | `#7BD88F` / `#FFB38A` / `#FF9A93` | Status icons, short labels, alert edge |
| `scrim` | `#000000` at 78 % | Badges on posters, subtitle box |
| Player overlay | white `#FFFFFF`; round controls white 18 %; seek track white 30 % | Only on top of video, always over the player veils |
| QR code | modules `qrModule` `#000000` on `qrBackground` `#FFFFFF`, quiet zone of 4 modules | Pairing QR code only (D4), the same in every theme: cameras read dark modules on a light square |

The high-contrast theme replaces every role with the Repère values in the tokens file. Its player
values (`scrim` 90 %, controls 25 %, track 40 %) are proposals, to check on screen.

### 2.2 Brand colours

`#FF5A36` (logo on dark), `#E8431F` (logo on light). **Only for the logo and the app icon.** See
[logo.md](logo.md).

### 2.3 Flutter mapping

- One `ThemeExtension<DvlTheme>` per theme holding the colour roles, text styles, focus values and
  motion durations from the tokens; `ThemeData` gets `brightness: dark`,
  `scaffoldBackgroundColor: background`, `colorScheme` mapped as `primary: accent`,
  `onPrimary: onAccent`, `surface: surface`, `onSurface: text`, `error: error`,
  `outline: border`.
- Fonts are **assets** in each app (`Fraunces` variable font, `Atkinson Hyperlegible Next` 400 and
  700), declared in `pubspec.yaml` with their OFL licence file. No `google_fonts` download at run
  time: the product must work offline.
- The user text size (100, 125, 150 %) is applied through `MediaQuery.textScaler`, on top of the
  layout scale below. Layouts must not clip at 150 %: text wraps, rows grow in height.

## 3. Layout (TV)

### 3.1 Canvas and scaling

- Design canvas **1920 × 1080**. All numbers on this page are canvas pixels. At run time the whole
  UI is scaled by `screenHeight / 1080` (4K: × 2, 720p: × 0.667), so the layout is identical on every
  TV. Use a single scale helper; never mix scaled and unscaled sizes.
- Spacing scale: 2, 4, 6, 8, 10, 12, 14, 16, 18, 20, 24, 28, 32, 40, 48, 56, 64, 72, 96. Use only
  these.

### 3.2 Screen frame

| Zone | Position and size | Content |
|---|---|---|
| Left menu | x 0, full height, **300** wide, `menuBackground` | Logo, main entries, Search and Settings at the bottom |
| Header | top **48**, height **56**, right edge at **1824** (96 from the right) | Clock, weather, profile chip |
| Content | from x **372** (menu + 72) to x **1824** | Screen title at top 150 to 168, then the content |
| Key hint bar | top **1000**, height 37, from x 372 | Key hints, see 6.5 |

Full-screen screens (player, first launch, « Qui regarde ? ») have no menu; their content keeps the
96 px side margins.

Overscan: modern TVs and PC monitors show the full frame. The menu icons (x 52) are inside 96 px, so
if a TV crops the edges, add an « Ajuster aux bords de l'écran » setting that insets the whole UI by
up to 5 % (96 × 54 px). Text never starts closer than 48 px to an edge.

## 4. Typography

Fonts: **Fraunces** for titles, **Atkinson Hyperlegible Next** (AHN) for everything else. Line height
1.2 for titles and one-line labels, **1.35** for body text and descriptions (the Penpot text styles
are stored at 1.2 by mistake; use these values).

| Style | Font, weight, size | Use (mockup example) |
|---|---|---|
| Display title | Fraunces 600, 96 | Featured film on the home screen (« Sintel ») |
| Screen title | Fraunces 600, 64 | « Films », « Réglages » |
| Player title | Fraunces 600, 44 | Title in the player overlay |
| Dialog title | Fraunces 600, 36 | « Installer « Visualiseur musical » ? » |
| Section title | Fraunces 600, 36 | « Derniers ajouts » |
| Poster title | Fraunces 700, 24, white | Title on a poster |
| Eyebrow | AHN 700, 24, upper case, letter spacing 3, `accent` | « REPRENDRE LA LECTURE », « LECTURE ET VISION » |
| Lead | AHN 400, 28, line height 1.35 | Film synopsis |
| Body | AHN 400, 26 | Metadata line (« 2010 · Animation · 15 min · Tous publics »), menu entries |
| Body small | AHN 400, 24 | Descriptions, counters, key hint actions, chip labels |
| Label | AHN 700, 26 | Buttons, setting names, active menu entry, setting values |
| Label small | AHN 700, 24 | Badges, key caps, dialog buttons, list items |
| Clock | AHN 700, 30 | Header clock |
| Subtitle | AHN 700, 40, white | Subtitles in the player |

Nothing on the TV is smaller than **24**. The phone styles are in [section 9](#9-phone-remote).

## 5. Icons

- One set of 64 line icons, Penpot component group `Icônes / <name>` (home, film, series, music,
  podcast, star, ext, search, settings, play, pause, rewind, forward, cc, audio, check, x, info,
  alert, refresh, server, shield, user, users, lock, wifi, remote, cast, queue, library, ...).
  Export them as SVG and draw them in `text` colour (or `onAccent` on the accent).
- Sizes: 32 in the menu and settings rows, 28 in buttons, 24 in chips, key caps and lists, 22 in
  badges, 36 in the player controls.
- An icon next to a visible label is decorative (`excludeSemantics`). An icon alone (player
  controls, phone buttons) gets an explicit accessible name (« Reculer de 10 secondes »).
- **Widget icons** (ADR 0006, section 5): the closed list of names an extension may give in an
  `icon` block of its home-screen widget. The daemon refuses any other name (`ICONS` in
  `daemon/mediad/extensions/widgets.py`); each client draws them with its own icons, at 32.

  | Name | Shows | Name | Shows |
  |---|---|---|---|
  | `sun` | Clear sky | `info` | Information |
  | `sun-cloud` | Sun and clouds | `alert` | Warning |
  | `cloud` | Clouds | `check` | Done, valid |
  | `rain` | Rain | `star` | Favourite, rating |
  | `storm` | Thunderstorm | `clock` | Time, duration |
  | `snow` | Snow | `calendar` | Date, event |
  | `fog` | Fog | `film` | Movie |
  | `wind` | Wind | `series` | Series |
  | `moon` | Clear night | `music` | Music |
  | `thermometer` | Temperature | `podcast` | Podcast |
  | | | `news` | News |

  The block always has a `label`, read by the screen reader: the icon never says something alone.

## 6. Components (TV)

Every interactive component below is focusable, shows the focus ring of 6.1 and has the semantics
listed. Sizes are canvas pixels.

### 6.1 Focus ring

- Stroke **5** in `focus`, drawn **6** outside the element bounds; outer radius = element radius +
  11 (pill buttons stay pills). It sits on top of everything around it and is never clipped by a
  scroll view: give rows enough padding (at least 11) for it.
- Posters and tiles also scale to **1.05** in 150 ms, ease-out. With « Réduire les animations » (or
  the system setting `MediaQuery.disableAnimations`) the scale is off and the ring appears at once.
- In the player the ring is white `#FFFFFF`, same width and gap.
- Exactly one element has the ring. While a dialog is open, the ring is inside the dialog.
- Code today (`apps/desktop/lib/focus_style.dart`) draws a 4 px white outline: update it to these
  values.

### 6.2 Buttons

| Variant | Fill | Edge | Label | Use |
|---|---|---|---|---|
| Primary | `accent` | none | `onAccent`, Label 26 bold | The one main action of a screen or dialog (« Reprendre », « Accepter et installer », « Réessayer ») |
| Secondary | `surface2` | none | `text`, Label 26 bold | Other actions (« Depuis le début », « Plus d'infos », « Annuler ») |
| Outline | none | 2 px `border`, inside | `text`, Label 26 bold | Low-emphasis actions |

- Height **68** (standard) or **76** (hero, home screen), **64** in dialogs and alerts with Label
  small 24. Fully rounded (radius = height / 2). Padding 24 left and right, minimum width 200.
- Optional leading icon 28, gap 12. Content centred.
- Labels are always **bold**, on every state (the mockup shows some secondary labels in regular:
  fix in code, keep bold).
- At most **one primary button** visible per screen region.
- States: focused = ring (6.1), no colour change; disabled = 40 % opacity and still focusable so a
  screen reader can read it, announced « indisponible ».
- Semantics: `button: true`, label = visible text, `enabled` state.

### 6.3 Left menu

- Logo at x 48, y 52: `dvl-symbole-dark.svg` 48 high, then the wordmark (`dvl-texte-dark.svg`) 36
  high, gap 14. It is the first item in reading order, accessible name « DVL, accueil ».
- Entries: Accueil, Films, Séries, Musique, Podcasts, Favoris, Extensions from y 150, and Recherche
  (y 858), Réglages (y 934) at the bottom. Item **252 × 64** at x 24, radius 14, pitch 76 (gap 12).
- Inside an item: icon 32 at x 52 (relative to the screen), label at x 100, Body 26.
- **Inactive**: no fill, icon and label `textSecondary`, label regular.
- **Active** (current screen): fill `surface2`, label `text` bold, plus a marker bar **6 × 36**,
  radius 3, `accent`, at the left edge of the item, vertically centred. The active state is never
  shown with the ring.
- **Focused**: ring around the 252 × 64 item.
- Up and Down move inside the menu, Right enters the content (to the last focused element of that
  screen, or its initial focus), Enter opens the screen. Semantics: the menu is a navigation
  landmark; each item is a link with `selected` for the active one.

### 6.4 Header

- Clock « 20:45 », Clock style, `text`, at x 1290, top 58 (24 h format, no seconds).
- Weather (optional, only if the widget extension provides it): icon `sun` 32 then « 14 °C » Body 26
  `textSecondary`, gap 10. Not focusable.
- Profile chip: **234 × 56**, radius 28, `surface`; avatar circle 48 in `accent` with the initial in
  Label small `onAccent`; name Body small `text`; chevron `down` 24 at the right. Focusable, opens the
  profile menu (D1). Semantics: « Camille, profil, ouvre un menu », button.

### 6.5 Key hint bar

- At y 1000, a row of hints, gap 40 between hints. A hint = key cap + action, gap 12.
- Key cap: 2 px `textSecondary` edge (inside), radius 8, padding 12 × 4, minimum 37 high, key name
  in Label small 24 `text` (« ← ↑ → ↓ », « Entrée », « Retour », « Menu »).
- Action: Body small 24 `textSecondary` (« Se déplacer », « Choisir », « Revenir », « Options »).
- Shows only the keys that do something on the current screen and focus. Not focusable; its content
  is part of the spoken help (« Aide » key). Hints never overlap: lay them out with a `Row` and gaps,
  never with fixed x positions.

### 6.6 Posters, thumbnails and badges

| Variant | Size | Use |
|---|---|---|
| Poster in a row | 180 × 246 | Home rows |
| Poster in a grid | 176 × 264 | Films, Séries grids (7 per row, gap 24 horizontal, 38 vertical) |
| Square | 220 × 220 | Albums, podcasts |

- Radius 18, image `cover`. When there is no image: a diagonal gradient from the item's colour to a
  dark tone, a white 13 % circle « motif » and the type icon (film, music...) 35 at top left.
- Bottom veil: gradient from transparent to black 82 % on the lower 55 %. Title Poster title 24
  white, at 14 from the left and bottom, 2 lines max with ellipsis. Over an image, the veil is at its
  full 82 % from a third of its height: with the plain gradient, a title of two lines falls to 2:1 on
  a white poster, under the 4.5:1 of [section 10](#10-accessibility-rules).
- **Badge** at top left, 10 from the edges: height 37, radius 20, `scrim` (black 78 %), padding
  10 left / 14 right, icon 22 + Label small 24 white, gap 6. Variants: « ✓ Vu » (check), « ▷ En
  cours » (play outline).
- In-progress item: progress bar 6 high, radius 3, `accent` on white 20 %, 14 from the sides and
  12 from the bottom, and the badge « En cours » (« Started », rule 5). The remaining time is in the
  accessible name.
- Semantics: button; label = « title, year, duration, state, position » (« Charge, 2022, 4 min, 3
  sur 10 »). Watched: « vu »; in progress: « 9 minutes restantes ».

### 6.7 Filter chips

- Height **52**, fully rounded, padding 18, gap 14 between chips.
- **Selected**: `surface2` fill, check icon 24 in `accent`, gap 8, label Label small 24 bold `text`.
- **Not selected**: 2 px `border` edge, no fill, label Body small 24 regular `text`.
- Only one chip of a group is selected (radio behaviour) unless the screen says otherwise; Enter
  selects. Semantics: `selected` state, « Non vus, filtre, sélectionné ».

### 6.8 Settings: tab list, setting rows, switches, value pickers

- Layout (T20 to T27): tab list x 372, **360** wide; vertical separator 2 wide `surface2` at x 752;
  panel from x 776 to 1824 (**1048** wide). Panel starts with an Eyebrow section title.
- **Tab**: 360 × 59 (grows with text), radius 16, icon 28 + Body 24, gap 16, padding 24. Active tab
  = `surface2` fill + accent marker bar 6 × 36 at its left edge + label bold. « Administration » sits
  at the bottom.
- **Setting row**: `surface`, radius 16, padding 28, gap 10 between rows. Height 78 (name only) or
  108 (name + description). Name Label 26 `text`; description Body small 24 `textSecondary`, 6 below.
  The control is at the right, 28 from the edge, vertically centred.
- **Switch**: track **84 × 44**, radius 22; knob 34 × 32, radius 16, 6 from the track edge.
  On: track `accent`, knob `onAccent` at the right with a check icon 20 in `accent`.
  Off: track `surface2` with 2 px `border` edge, knob `textSecondary` at the left.
  The state is also **written** at the left of the track: « Activé » / « Désactivé », Body small 24
  `textSecondary`, gap 16. Enter toggles. Semantics: `toggled` + label (« Lecture vocale, activé,
  interrupteur »).
- **Value picker** (« ‹ 125 % › », « ‹ Normale › »): chevrons 24 `text`, value Label 26 `accent`,
  gap 16. Left and Right change the value, the new value is announced. Semantics: slider or
  adjustable with `value`, `increasedValue`, `decreasedValue`.
- **Link row** (opens a sub-page): leading icon 32, name Label 26, chevron right 24 at the right.
- **Credit row** (« Credits », #518): a setting row that only shows. An approved TMDB logo, **24**
  high (half the DVL symbol of the menu, so less prominent than the DVL logo, as the TMDB terms ask),
  in the place of the icon, then the credit of 12 as its name. It takes the focus so the arrows reach
  it; Enter does nothing. Semantics: an image named « TMDB logo. » followed by the credit, no button.
- The focus ring is around the whole row. Settings apply at once (no « Save » button), announced
  « Réglage appliqué ». Back goes to the tab list, then to the menu.

### 6.9 Progress bar

- Height **10**, radius 5, track `surface2`, fill `accent` (home hero: 560 wide). Always followed by
  the remaining time in text (« 9 min restantes », Body small `textSecondary`, gap 24).
- In the player: full width (1728), track white 30 %, fill `accent`, head circle 24 white; times
  Label small 24 white below (« 6:12 » left, « -8:36 » right).

### 6.10 Home hero

- Backdrop image of the featured item over the whole screen (gradient placeholder `#B9693A` →
  `#3A2216` when there is none), then a left veil (`background` 92 % → 0, 1300 wide) and a bottom
  veil (0 → `background` 96 %, from y 560). Text always sits on the veils, never on the raw image.
- Eyebrow at y 168, Display title (2 lines max), metadata Body `textSecondary`, synopsis Lead `text`
  800 wide (3 lines max), progress (6.9), then the buttons at y 530: hero primary « Reprendre » with
  play icon, secondary « Depuis le début », secondary « Plus d'infos » with info icon, gap 20.
- Then a row: Section title + counter Body small `textSecondary`, posters 180 × 246 with gap 24 at
  y 718. Rows scroll horizontally, keeping the focused poster fully visible with its ring.

### 6.11 Dialogs and menus

- Centred over a `background` 70 % scrim. Box `surface`, radius 18, 2 px `border` edge, padding 48
  (32 for the profile menu). Width 980 (D2, D3, D4) or 560 (D1).
- Header: optional icon tile 96, then Dialog title 36 and a Body small `textSecondary` line.
- Lists inside use Eyebrow section titles, items Label small 24 with a 24 icon (`success` check for
  « pourra », `textSecondary` cross for « ne pourra pas »).
- Information note: `surface2`, radius 18, padding 20, shield icon 28 in `accent` + Body small.
- Buttons at the bottom, height 64: cancel (secondary) at the left, main action (primary) at the
  right. **Initial focus on the safe action** for anything that installs, deletes or quits; on the
  main action otherwise. For the permissions dialog (D2) the mockup puts it on « Accepter et
  installer »: keep that only because the dialog lists the permissions just above.
- Focus is trapped in the dialog; Back closes it and returns the focus to the element that opened
  it. Semantics: `scopesRoute`, `namesRoute` with the title, the title is read first.
- Pairing dialog (D4): the QR code square 400 (quiet zone included) at the left, a gap of 48, then the
  code column (address, the 6 digits in Display, the time left). When phones cannot reach the daemon,
  a sentence that says why takes the 400 width of the QR code. Initial focus on Close, or on « New
  code » once the code has expired.
- Profile menu (D1): avatar 72, name Label 30, role Body small; option rows 528 × 68 radius 14,
  icon 32 + Label small; « Fermer » secondary at the bottom.

### 6.12 Video player overlay

- Over the video: top veil black 80 % → 0 (220 high), bottom veil 0 → black 92 % (460 high).
- Top left: « Quitter la lecture » pill 380 × 64 `surface2` (icon 25 + Label small), then Player
  title 44 white, then « 2010 · Licence CC BY 3.0 » Body small `#DDDDDD`. Top right:
  « 20:45 · fin à 20:54 » Label 26 white.
- Subtitles: box black 78 %, radius 8, centred, max 800 wide, padding 24 × 14, Subtitle 40 white.
  They stay above the controls, never hidden by them. Their size, colour and background follow the
  subtitle settings (T21).
- Subtitle settings (T21, chosen by the product owner on 5 December 2026, #377; values in the
  `subtitle` entry of the tokens): size 75 to 200 % by 25 (the box max width grows in proportion);
  text colour White `#FFFFFF`, Yellow `#FFD60A`, Amber `#F2B544` or Cream `#F4F1EA` (colours already
  in the tokens, each 4.5:1 at least on both boxes); background None, Translucent box (`scrim`) or
  Opaque box (black); with None the text gets a 2 px black outline. Delay -5 to +5 s by 0.1 s, in
  T21 for the profile and in T15 for the video that plays only.
- Seek bar at y 820 (6.9). Controls at y 896, from the left as in most players: round « Reculer
  10 s » and « Avancer 10 s » **76** (white 18 %, icon 36 white) around Play/Pause **100** in `accent`
  with the icon in `onAccent`, gap 62; then the volume (round mute, minus and plus 76, the level
  written in Label white between them, gap 16); at the right, the « Sous-titres et audio » pill 380 ×
  64 `surface2` with icon 25 + Label small. (Layout chosen by the product owner on 2 December 2026:
  the volume had no place, and the two pills and the volume did not fit in one row.)
- Behaviour: the overlay appears on the first key press and **stays while it has the focus** (no
  timed hiding during navigation); it hides 5 s after the last key only while playing, and never
  when « Réduire les animations » or the screen reader is on. Initial focus on Play/Pause. Left and
  Right on the bar seek 10 s, announced (« Reculé de 10 secondes, 6 min 02 »). First Back hides the
  overlay, second Back leaves the player (also the « Quitter » button). The Menu key opens
  « Sous-titres et audio » (T15). Track changes are announced through a polite live region.
- Playback is always `media_kit` (libmpv); the overlay is a Flutter layer on top of `Video`.

### 6.13 States: empty, loading, error

- **Empty** (E01): icon 96 `textSecondary`, Section title, one sentence Body, one primary button
  that fixes it (« Ajouter une source »), with the focus.
- **Loading** (E02): skeleton posters in `surface` (no shimmer when « Réduire les animations » is
  on) and a text « Chargement de la médiathèque… » for the screen reader. Never a spinner alone.
- **Alert** (E03, source unreachable): box `surface`, radius 18, **3 px `error` edge**, padding 28;
  alert icon 28 + title Label 28 in `error`; explanation Body small `text` saying what happened, when
  and what to do; actions at the right (primary « Réessayer », secondary « Sources »), focus on the
  primary. The rest of the screen stays usable.
- **No result** (E04), **playback error** (E05), **wrong profile code** (E06): same pattern; the
  error text is announced (assertive live region) and the focus goes to the field or action to
  retry. An error message always says what to do next.

## 7. Screens

All screens are in the Penpot page « Prototype · Veillée · nouveau ». Each one: initial focus first,
Back behaviour second.

| Id | Screen | Initial focus | Back |
|---|---|---|---|
| T01 | Qui regarde ? (profiles) | Last used profile | Asks « Quitter DVL ? » |
| T02 | Code du profil | First code digit | Profile list |
| T03 | Premier lancement | « Commencer » | Previous step |
| T04 | Accueil | « Reprendre » (or first item of the first row) | Asks « Quitter DVL ? » |
| T05, T07 | Films, Séries | First poster (or the last one focused) | Menu entry of the screen, then Accueil |
| T06, T08 | Fiche film, fiche série | « Reprendre » or « Lire » | The poster it came from |
| T09, T37, T38, T10 | Musique (albums, artistes, morceaux), Album | First item | Previous screen |
| T11 | Podcasts | First podcast | Menu |
| T12 | Recherche | Search field | Menu |
| T13 | Favoris et listes | First item | Menu |
| T14 | Lecteur vidéo | Play/Pause | Hide overlay, then leave |
| T15 | Lecteur · sous-titres et audio | Current track | Player |
| T16 | Lecteur musique | Play/Pause | Previous screen, music keeps playing |
| T17 to T19 | Extensions (installées, catalogue, détail) | First extension / main action | Previous screen |
| T20 to T27 | Réglages (accessibilité, sous-titres, affichage et thèmes, lecture, profil, contrôle parental, appareils et télécommande, système) | First row of the panel | Tab list, then menu |
| T28 to T34 | Administration (tableau de bord, profils, sources, ajouter une source, corriger une identification, extensions et sécurité, journal) | First action | Previous screen |
| D1 to D3 | Menu du profil, permissions d'installation, ajouter un podcast | See 6.11 | Close |
| D4 | Appairer un téléphone (code and QR code) | Close, or « New code » once expired | Close |
| E01 to E06 | States, see 6.13 | The fixing action | Previous screen |

## 8. Focus and navigation rules

- Keys: arrows move the focus to the nearest element in that direction; Enter, numpad Enter, Space
  and Select activate; Escape, Back, and Backspace outside a text field go back; Menu (or the
  context key) opens the options of the focused item. The phone remote sends the same keys. Current
  implementation: [desktop keyboard navigation](../desktop/keyboard-navigation.md).
- **The focus never gets lost**: at an edge with nothing beyond, it stays put and a short discreet
  sound plays (if sounds are on). It never jumps to an invisible element.
- **Memory**: coming back to a screen or a row restores the last focused element; closing a dialog
  returns the focus to its opener.
- Grids move cell by cell; going down from a partial last row goes to the last item. Rows scroll so
  that the focused item and its ring are fully visible, with at least one item of the next row
  peeking out.
- Reading order = focus order: logo, profile, menu entries, then the content from top to bottom and
  left to right, then « Retour ». The key hint bar is not in the order.
- Back from the home screen asks « Quitter DVL ? » instead of quitting.

## 9. Phone remote

Canvas **390 × 844** dp (Android), `background` page, side margins 20. Same colour roles and fonts
as the TV.

| Element | Spec |
|---|---|
| Status line | Device name in Fraunces 600, 26 (« Salon »); connection chip 36 high, radius 18, `surface`, wifi icon 20 in `success` + « Connecté » Label 15; settings icon button 28 (48 dp target) |
| Now playing card | `surface`, radius 16, 350 × 92, thumbnail 64 radius 10, title Label 18, « En lecture · 6:12 / 14:48 » Body small 15 `textSecondary`, progress 6 high in `accent` on `surface2`; tapping it opens « En cours de lecture » |
| Direction pad | Circle 250 in `surface`; arrows 36 in `text` with 48 dp targets; OK circle 92 in `accent`, « OK » Label 24 `onAccent` |
| Button grid | Rows of 3 (108 × 64) and 4 (80 × 72), radius 14, `surface`, gap 12; icon 24 above a Label 15; Play/Pause 126 × 64 in `accent` |
| Tab bar | 104 high, `menuBackground`, top separator 1 `surface2`; 4 tabs (Pilotage, Médiathèque, File, Envoyer); icon 24 + Label 15; active tab = `accent` pill 50 × 32 behind the icon + bold `text` label, others `textSecondary` |

Rules: every target is at least **48 dp** with a visible text label; accessible names are explicit
(« Haut », « Bas », « OK », « Volume plus »); everything works with a single tap (swipes on the pad
are only shortcuts); the system font size is followed up to 200 % without truncated text; haptic
feedback can be turned off in « Réglages de l'appli ». Current state of the app:
[mobile accessibility](../mobile/accessibility.md).

## 10. Accessibility rules

Target **WCAG 2.2 AA** on both apps. Every pull request that touches the interface checks this list.

| Rule | Requirement |
|---|---|
| Text contrast | 4.5:1 at least against its real background (veils included); 3:1 for icons, edges of controls, focus ring and graphic states. Use only the checked pairs of the [style guide](style-guide.md#2-colours) |
| No colour alone | States are written and have an icon: « Vu », « En cours », « Activé », error titles with an alert icon |
| Focus visible | Ring of 6.1 on every focusable element, never removed, never clipped, never only a colour change of the element itself |
| Keyboard / remote only | Every action reachable with arrows, Enter, Back, Menu; no hover-only or long-press-only action; no keyboard trap except inside a modal dialog, which Back closes |
| Semantics | Every interactive widget has `Semantics` with role (button, link, toggle, slider, text field, image), name, state (`selected`, `toggled`, `enabled`, `value`) and, in lists, its position (« 5 sur 8 ») |
| Landmarks and headings | The menu is navigation, the content is the main region; screen title = heading level 1, section titles level 2 |
| Announcements | The screen name and the focused element on arrival (« Accueil. Reprendre Sintel, 9 minutes restantes, bouton »); value changes and setting changes (« Réglage appliqué »); errors in an assertive live region, track changes in a polite one |
| Screen reader and speech | Works with NVDA (Windows), Orca (Linux) and the built-in speech synthesis setting; TalkBack on the phone |
| Text size | 100 / 125 / 150 % on the TV, system size up to 200 % on the phone, without clipping or overlap |
| Motion | « Réduire les animations » (and the system setting) removes scaling, fades, parallax, auto-scroll and the autoplay of trailers; nothing flashes more than 3 times per second |
| Time | No timed hiding while the user navigates; nothing important disappears on a timer; pairing codes show their remaining time in text and can be renewed |
| Media | Subtitles and audio tracks reachable in 2 key presses from the player; subtitle style adjustable (T21); audio description track selectable when present |
| Targets (phone) | 48 dp minimum, 8 dp apart |
| Language | The app declares English (Flutter's default locale) and the built-in speech uses an English voice when the system has one; proper names (film titles) are read as they are |

## 11. Motion

| Movement | Duration | Easing | With « Réduire les animations » |
|---|---|---|---|
| Focus ring move | 150 ms | ease-out cubic | Instant |
| Focused poster scale to 1.05 | 150 ms | ease-out cubic | None |
| Page change (fade) | 200 ms | ease-out cubic | Instant |
| Row scroll to keep the focus visible | 200 ms | ease-out cubic | Instant jump |
| Player overlay show / hide | 150 ms fade | linear | Instant, and no automatic hiding |

## 12. Wording

- Short verbs on buttons (« Reprendre », « Réessayer », « Accepter et installer »), sentence case.
- Metadata joined with « · »: « 2010 · Animation · 15 min · Tous publics ».
- Durations: « 15 min », « 1 h 32 », « 9 min restantes »; player times « 6:12 » and « -8:36 ».
- Counts with their noun: « 10 films · 2 non vus · 1 en cours ».
- Errors: what happened, since when, what to do (« Dernier contact à 20:31. Vérifiez que le NAS est
  allumé et sur le même réseau. »).
- Credits: « This product uses TMDB and the TMDB APIs but is not endorsed, certified, or otherwise
  approved by TMDB. » (the notice of the daemon, word for word, rule 5), with the TMDB logo in
  Settings, « Credits » (6.8, credit row), and at the end of every page that shows TMDB data (on Home and in
  the grids, which scroll with the focus: under them, always in view), and the film licence on its
  page.

## 13. Mockup fixes still to make

Found while reading the Penpot file on 16 November 2026. The code follows this page, not the
mockup, on these points.

| # | Where | Problem | Fix |
|---|---|---|---|
| 1 | Colour `Veillée/Bordure` and every outline | `#5C6175` is 2.99:1 on the background (fails 3:1) | `#666B80` |
| 2 | Left menu, every screen | Placeholder square + « Veillée » wordmark | DVL symbol and wordmark (6.3) |
| 3 | Text styles « interligne 1.35 / 1.4 » | Stored with line height 1.2 | 1.35 and 1.4 |
| 4 | T20 Réglages · Accessibilité | Key hints overlap (« Se déplacer » runs into « Entrée ») | Gap 40 between hints |
| 5 | T14 player, T20 rows | Some labels render as the placeholder « Libellé » and some text boxes are 1 × 1 | Reset the component overrides, set texts to auto-width |
| 6 | Buttons on T04, D1, D2, E03 | Non-focused secondary labels in regular weight | Bold, as in the component |
| 7 | D1 profile menu | Focus ring 4 px with a 3 px gap | 5 px with a 6 px gap |
| 8 | T14 player | Ring gap 5 px | 6 px |
| 9 | Posters in focus | The 1.05 scale is not shown | Show it on the focus demo (F01 to F05) |
| 10 | Old colour groups « A · Veillée », « B · Matinée », « C · Repère » | Duplicates of the new ones | Delete when no screen uses them |
| 11 | The 20 stray « Rectangle » shapes next to « 00 · Sommaire » | Leftovers | Delete |

## 14. Definition of done for a screen

- Colours, fonts and sizes come from the tokens; no hex code outside the theme definition.
- Initial focus, Back and focus memory follow [section 7](#7-screens) and [section 8](#8-focus-and-navigation-rules).
- Every interactive element has the ring, `Semantics` and an English label; the screen announces
  itself on arrival.
- Checked at 1920 × 1080 and 1280 × 720, at 150 % text size, with « Réduire les animations » on,
  and with NVDA or Orca reading the focus; on the phone, at 200 % system font with TalkBack.
- The component docs (`docs/desktop/`, `docs/mobile/`) say what was built and what is left as a
  `shortcut:`.
