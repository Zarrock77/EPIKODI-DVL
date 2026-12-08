# Desktop app: progress and watched marks

Part of the [desktop app documentation](README.md). Sections 6.6 and 6.9 of the
[interface specification](../design/ui-spec.md); user story #115, task #289.

On a poster, an episode row or a detail page, the user sees at once what is started and what is
watched (`lib/watch_marks.dart`).

## Where the state comes from

The catalogue gives a `progress` with each movie and each episode, for the active profile
([progress](../daemon/progress.md)): the resume point, the duration the player measured, and
whether it was watched. The client turns it into a `WatchProgress`:

| State | Rule | Shown |
|---|---|---|
| Not started | No resume point, not watched | Nothing |
| In progress | A resume point (it wins over « watched »: a movie watched and started again is in progress) | « Started » badge, a bar of the part watched and the time left when the duration is known |
| Watched | Watched, no resume point | « Watched » badge |

A series has no state of its own: its episodes do.

## The marks

- **Badge** (`WatchBadge`, ui-spec 6.6): an icon and a word in `playerText` on the `scrim` role (white on black at 78 % in Veillée), height 37,
  fully rounded, 10 px from the top left corner of a poster. « Started » with a play icon, «
  Watched » with a check. The type icon of a poster moves under the badge.
- **Bar on a poster**: 6 px high, `accent` on white 20 % (`PictureShades.posterTrack`), 14 px from the sides and 12 from the
  bottom; the title moves above it.
- **Bar on a row or a page** (`WatchBar`, ui-spec 6.9): 10 px high, 560 wide, `accent` on
  `surface2`, then the time left written: « 9 min left », « 1 h 32 left ».

The word is never left out and the bar is never the only sign: the state never relies on colour.
The black backing keeps the white word above 4.5:1 on any poster, light or dark.

## Where they show

| Where | Marks | Spoken label |
|---|---|---|
| Movies grid | Badge, bar | « Spring, in progress, 9 minutes left, 2 of 120 », « Big Buck Bunny, 2008, watched, 1 of 120 » |
| Home rows | Badge, bar | « Spring, movie, in progress, 9 minutes left, 1 of 3 » in « Recently added » ([home-screen.md](home-screen.md#screen-reader)) |
| Episode rows | Badge, bar and time left | « Episode 2, The title, in progress, 9 minutes left, 2 of 8 », « Episode 1, Pilot, watched, 1 of 8 » ([series-page.md](series-page.md)) |
| Movie page | Badge, bar and time left | « In progress, 9 minutes left », « Watched » ([detail-pages.md](detail-pages.md)) |

The badge and the bar are not read out themselves: the label of the poster, the row or the page
says the state. The time left is rounded up to the minute; « in progress » comes alone when the
player reported no duration.

## Keeping it up to date

The player saves the progress on the daemon. When a page above them closes (the player, a detail
page), the movie page, the episodes of the series page, the Movies grid and the home rows are read
again, in place, through the `RouteObserver` of `SalonApp`: the marks follow, and the focus stays.
A profile switch from the header works the same way: « Who is watching? » is a page above the
shell, so once it closes the grid and the rows show the marks of the new profile
([profiles.md](profiles.md)).

## Tests

- `test/poster_grid_test.dart`: the three states on grid posters (labels, badge words and icons,
  the bar only on the started one), and the contrast of the badge on a white and a black poster.
- `test/home_section_test.dart`: the states in the home rows.
- `test/profile_menu_test.dart`: the Movies grid after a profile switch.
- `test/series_page_test.dart`: the states of the episodes, read again after the player.
- `test/detail_page_test.dart`: the state of a movie page.
- `test/daemon_client_test.dart`: `WatchProgress` from the catalogue and its rules.

## Limits

- The badge says « Started » where ui-spec has « En cours »: the interface is in English for now,
  and « In progress » does not fit a poster at the size of the spec. The spoken label says « in
  progress ».
- The time is on the badge of no poster: it is in the spoken label, and written on the rows and
  pages.

See [known-limits.md](known-limits.md).
