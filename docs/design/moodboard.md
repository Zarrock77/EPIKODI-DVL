# Moodboard

Part of the [design documentation](README.md). Task #168 of user story #167.

Every visual element of the product identity, with its origin and licence. An element without a
clear licence is not used. No existing brand is imitated.

## Reference images

The moodboard is made of our own screens, exported from the Penpot mockup (file « Design », page
« Prototype · Veillée · nouveau »). They show the mood the interface aims for: a warm evening scene,
large posters, a calm menu and a strong focus ring. No third-party photo is used.

| Image | What it shows | Origin | Licence |
|---|---|---|---|
| ![Home screen](images/veillee-home.jpg) | Home: backdrop of the featured film, « Resume » with the focus ring, latest additions | Penpot mockup, drawn by the group | Project's own |
| ![Movies grid](images/veillee-movies.jpg) | Movies grid: filters, posters, « Watched » and « In progress » badges, focused poster | Penpot mockup | Project's own |
| ![Video player](images/veillee-player.jpg) | Player overlay: subtitle on a dark box, progress, round controls | Penpot mockup | Project's own |
| ![Accessibility settings](images/veillee-settings.jpg) | Settings: tab list, setting rows, switches, value pickers | Penpot mockup | Project's own |
| ![Phone remote](images/veillee-remote.jpg) | Phone remote: now playing card, direction pad, large buttons | Penpot mockup | Project's own |
| ![Design system](images/veillee-system.jpg) | Colours and components of the Veillée theme | Penpot mockup | Project's own |

The backdrop, the « moon » and the dunes in the screens are flat shapes and gradients drawn in
Penpot, not photos. The posters are gradients with the film title: no poster image is stored in the
mockup or the repository.

## Elements used

| Element | Origin | Licence | Note |
|---|---|---|---|
| DVL logo and app icon | Supplied by the group (Stanislas), 16 Nov 2026, files in [`logo/`](logo.md) | Project's own | Author and tool to record in [logo.md](logo.md#origin) |
| Fraunces | Google Fonts (Undercase Type) | SIL OFL 1.1 | Titles |
| Atkinson Hyperlegible Next | Google Fonts (Braille Institute) | SIL OFL 1.1 | All running text, also the high-contrast theme |
| Icons (64, `Icônes / ...` in Penpot) | Drawn in Penpot for the project | Project's own | Line icons, one set for every theme |
| Film titles in the mockup (Sintel, Big Buck Bunny, Tears of Steel, Elephants Dream, Cosmos Laundromat, Spring, Sprite Fright, Charge, Agent 327, Glass Half) | Open films of the Blender Foundation / Blender Studio | Creative Commons BY, version per film in the [demo library](../demo-library/media.md); Agent 327 is CC BY-ND and Sprite Fright's version is unclear, so neither is in the library | Placeholder content only; credited in the app |
| Film metadata and images in the app | TheMovieDB API | TMDB terms: attribution, no endorsement | The notice of the terms, « This product uses TMDB and the TMDB APIs but is not endorsed, certified, or otherwise approved by TMDB. », is shown with the data and in Settings, « Credits » |
| TMDB logo (`apps/desktop/assets/credits/tmdb-alt-short-blue.svg`) | « Alt short (blue) » of <https://www.themoviedb.org/about/logos-attribution>, downloaded on 2026-12-22 | TMDB trademark, used as the TMDB terms ask (section 3): to identify the use of TMDB, unmodified, less prominent than the DVL logo | Shown in Settings, « Credits », 24 high. One change to the file, none to the picture: its `<style>` rule (`fill:url(#linear-gradient)` on its only path) is written as the `fill` attribute of that path, as `flutter_svg` ignores `<style>` and drew the logo black. Colours, gradient and proportions are TMDB's |

Fonts are bundled with the apps (no download at run time, so the product works offline). The OFL
lets us ship them inside the app; the licence file goes next to the font files.

## AI declaration

- **Mockup** (Penpot file « Design »): _to complete by the group_: who drew it, and whether an AI
  tool (for example through the Penpot plugin) laid out part of the screens.
- **Design documents** in this folder: drafted by Claude Code from the Penpot mockup and from our
  decisions (name, logo, chosen direction), then reviewed by the group.
- **Logo**: see [logo.md](logo.md#origin). The earlier beaver logo drafts made with Claude are
  dropped and not used.
