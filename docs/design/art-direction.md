# Art direction

Part of the [design documentation](README.md). Task #169 of user story #167.

## The directions drawn

The Penpot file « Design » (page « Directions de design ») holds five directions. Each one is a full
theme: same screens, same components, only colours, fonts and the focus treatment change. Common
base: a living-room interface at 1920 × 1080 driven with arrows, Enter and Back (no mouse), a phone
remote at 390 × 844, WCAG 2.2 AA, the same key hint bar on every screen.

| Direction | Mood | Colours (background, text, accent) | Fonts (titles / text) |
|---|---|---|---|
| **A · Veillée** | Evening cinema: dark and warm, posters and backdrops fill the stage, fixed menu on the left | `#12141C`, `#F4F1EA`, `#F2B544` | Fraunces / Atkinson Hyperlegible Next |
| B · Matinée | Bright day: light, tabs at the top, large white cards | `#F5F1E8`, `#1B1D26`, `#1E4FD8` | Lexend / Figtree |
| C · Repère | High contrast: large tiles, one main action, labels everywhere | `#000000`, `#FFFFFF`, `#FFD60A` | Atkinson Hyperlegible Next (bold) |
| D · Sylve | Forest night: calmer dark green variant of Veillée | `#0F1A16`, `#EEF3EC`, `#7FD6A8` | DM Serif Display / Source Sans 3 |
| E · Craie | Light high contrast: counterpart of Repère | `#FFFFFF`, `#000000`, `#0040C1` | Atkinson Hyperlegible Next |

![Veillée home screen in the Penpot mockup](images/veillee-home.jpg)

## Decision

**Veillée is the main direction** and the default theme of DVL. It is the only direction carried
through every screen of the new design system (page « Prototype · Veillée · nouveau »: 50 screens,
error states, focus demo, accessibility annotations, phone remote).

Why Veillée:

- A media centre is mostly used in the evening, in a dim living room: a dark background avoids
  glare from 3 m, and posters stand out on it.
- Warm cream text on ink blue reaches 16.3:1, the accent 10:1: every text pair passes AA with a wide
  margin (see [style-guide.md](style-guide.md#2-colours)).
- Atkinson Hyperlegible Next for all running text was drawn for low vision; Fraunces is kept for
  titles only, at 24 px and more.
- The fixed left menu keeps the same landmarks on every screen, which helps arrow navigation and
  screen reader users.

Other themes: the scope keeps « one full theme plus one colour theme » (see `CLAUDE.md`). The second
theme is a high-contrast one (user story #156), built from the Repère values. Matinée, Sylve and
Craie stay in the mockup as drafts; they are not developed.

The DVL logo (orange-red, see [logo.md](logo.md)) does not change the interface palette: the
interface accent stays the Veillée amber, and the logo colour is used for the logo and the app icon
only.

## Vote

| Member | Main direction | Comment |
|---|---|---|
| Stanislas | Veillée | |
| | | |
| | | |

**Result:** Veillée, recorded on 16 November 2026. _The two other members fill in their row._
