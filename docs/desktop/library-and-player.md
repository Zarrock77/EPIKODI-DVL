# Desktop app: library

Part of the [desktop app documentation](README.md). Screens T05 and T07 of the
[interface specification](../design/ui-spec.md); user story #115, task #286.

The Movies and the Series sections of the [app shell](app-shell.md) show the catalogue of the daemon
([catalogue](../daemon/catalogue.md)) as poster grids: what the index found, not a live walk of the
shares.

## A section (`lib/library_section.dart`)

`LibrarySection` takes a `LibraryKind` (`movies` or `series`): the screen title, then one of five
states.

| State | When | What is shown |
|---|---|---|
| Loading | The first page is on its way | Skeleton posters and « Loading the movies… », read once by the screen reader (live region); no spinner |
| Indexing | No item yet, and a source is being indexed | The same skeletons and « Indexing the sources: 12 files found so far… », updated every second |
| Empty | No item and no index running | The type icon, « The library is empty » (no source) or « No movies yet » (sources without movies), one sentence and the « Add a source » button, focused |
| Error | The daemon cannot be reached or refuses | An alert box with a red edge, an icon and a title (never the colour alone): « The library cannot be shown », the daemon's message, and « Retry » (focused) and « Sources » |
| Ready | At least one item | The [grid](#the-grid-libposter_griddart) |

- The section reads the first page, then the sources and their index progress. An index adds its
  items to the catalogue only when it ends, and their posters are there at the end of the
  [enrichment](../daemon/enrichment.md#progress) that follows: while one runs, the section reads the
  progress every second (`pollEvery`), and it reads the library again at each of these ends, in place.
- When a source is added, removed or scanned again anywhere (« Add a source » here, the sources page from
  Settings or from the error), the app shell notifies every built section (`SourcesChanged`) and
  they read the library again. A section is built the first time it is opened.
- When a page above the shell closes (a movie page, the player), the Movies section reads the
  library again, in place (the `RouteObserver` of `SalonApp`): the state of its posters follows
  what was just watched ([watch-marks.md](watch-marks.md)).
- Only the latest read counts: a read, or a check of the index progress, that a newer read
  replaced (a source added while the library was being read) writes no state and polls no
  more, so an older answer never replaces a newer one and a single poll runs.
- « Add a source » runs the steps of the [sources page](sources.md) (`showAddSource`); « Sources »
  opens the sources page itself.

## The grid (`lib/poster_grid.dart`)

`PosterGrid` gets the first page from its section and loads the others itself, 50 items at a time
(`gridPageSize`), as their posters are built.

- **Layout** (ui-spec 6.6): posters 176 × 264, 24 apart in a row and 38 between rows, as many
  columns as fit (7 in the content of the 1920 × 1080 canvas). The grid leaves 24 around it, so the
  ring of a grown poster is never clipped.
- **Lazy**: a `GridView.builder` of `total` cells. A cell whose page is not loaded is a skeleton
  and asks for its page. The row below the last visible one is built too (`scrollCacheExtent`), so
  Down always has a poster to go to.
- **A page that fails** shows its posters as « Not loaded »: an alert icon, the text « Not
  loaded » and « Focus it to try again » (ui-spec 6.13), so it never looks like a page still
  loading. It is asked again when one of them gets the focus, never in a loop.
- **The library read again**: the loaded pages are dropped, and so are the answers still on
  their way (a counter of the reads, `_generation`): a page answered for the old library is
  never written into the new one, nor does it end a request for the same page made since.
- **Keys** (ui-spec 8): the arrows move cell by cell, one cell per press even when a held key
  presses faster than the frames (the grid remembers the poster it sent the focus to). Down from the row above an incomplete last row
  goes to the last item. Left in the first column goes to the menu (the action of the app shell).
  The other edges keep the focus where it is. Enter on a poster opens its page.
- **Scrolling**: the focused poster is scrolled just enough to be fully visible with its ring, in
  200 ms, at once when animations are off.
- **Focus memory**: one focus node per index, kept while the grid lives, so the app shell gives the
  focus back to the last poster when the user comes back to the section. After the library is read
  again the focus stays on the same index, or goes to the last poster when the list got shorter
  than it.
- **Focus look**: the ring of 6.1 (5 px, 6 px away) and a growth to 1.05 in 150 ms; both appear at
  once when animations are off.

## A poster

- **Image**: the thumbnail the daemon gives (`poster`, a daemon URL asked with the token), cropped to
  the poster (`cover`). Under it are the gradient and the type icon (a film, a series, at the top
  left): they show while the image loads, when there is none and when it cannot be loaded. An
  image that failed is asked again when the library is read again, when a new page of the grid
  comes, or when its poster is scrolled away and back.
- **Memory**: the image is decoded at the size it has on the screen, never above its own
  (`cacheWidth`, from the pixel ratio [`TvCanvas`](default-theme.md#scale) gives). Flutter keeps at
  most 100 MB of decoded images, about 560 posters at 1080p; the others are asked again to the daemon,
  on this machine.
- The title (2 lines at most) sits on a dark veil at the bottom. Over an image, the veil is at full
  strength from a third of its height, so that the title keeps 4.5:1 even on a white poster
  (ui-spec 6.6). It goes one pixel past the edges of the poster, or a light poster shows as a thin
  line there.
- A movie started or watched by the active profile has a « Started » badge and a bar, or a
  « Watched » badge ([watch-marks.md](watch-marks.md)).
- The background gradient and the veil are each drawn once into an image (`_Gradient`), which every
  poster draws inside its rounded corners: filling the shapes with a gradient took most of each
  frame with the renderer of the Windows app ([grid-measurements.md](grid-measurements.md)).
- **TMDB notice**: the text the daemon gives (`attribution`) is under the grid, always in view, once a
  page that was loaded carries TMDB data.
- **Screen reader**: the image is not read out. Each poster is a button named « title, year, state, position »: « Big Buck
  Bunny, 2008, 1 of 120 », « Spring, 2 of 120 » without a year, « Spring, in progress, 9 minutes
  left, 2 of 120 », « Big Buck Bunny, 2008, watched, 1 of 120 ». A poster not loaded yet is « Loading, 57 of
  120 », or « Not loaded, 57 of 120 » after a failure. The [built-in speech](screen-reader-check.md#built-in-speech-synthesis) reads the same text, with
  its role, when the poster gets the focus.

## Opening a movie or a series

Enter on a movie opens its page ([detail-pages.md](detail-pages.md)), where « Play » or « Resume »
pushes the `PlayerPage` with its `stream_url` (made absolute by the client) and a `NowPlaying` that
carries its `media_id`, so the daemon knows which library media plays: the resume of user story
#123 saves the position on it ([playback](playback.md),
[player channel](../daemon/player-channel.md)). Enter on a series opens its page: its seasons and its
episodes ([series-page.md](series-page.md)). Back returns to the poster.

The player has pages of its own: [playback](playback.md) (how a media is played, formats, the end
and the errors), the [player overlay](player-overlay.md) (the controls and their automatic hiding)
and the [player channel](player-channel.md) (what the daemon is told).

## Tests

`test/library_section_test.dart`, with the fake client of `test/fake_client.dart` on the TV canvas:
the posters and their spoken labels, the moves (the edges and the incomplete last row), a held key
that moves one row per press down and back up, and presses faster than the frames, the next page
asked while moving down with the focused poster in view, a failed page written and asked again, the
focus given back, the loading, indexing, empty and error states, a read that ends after a newer one
and a check of the index it replaced, Enter on a movie and its « Play », the speech synthesis, the
Series section, and the growth at once without animations. `test/poster_grid_test.dart` checks the
grid alone: a page answered after the library was read again, the focus when the list gets shorter,
the « Not loaded » poster and its contrast, and the three states of a poster.
`test/poster_image_test.dart` checks the images, served by `test/fake_images.dart`: the token and the
size decoded, the gradient while an image loads, without one and when it fails, a failed image asked
again, and the contrast of a title over a white one, read from the pixels drawn. The TMDB notice is
checked in `library_section_test.dart` and `home_section_test.dart`.
