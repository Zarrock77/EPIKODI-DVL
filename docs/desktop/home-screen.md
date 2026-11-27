# Desktop app: home screen

Part of the [desktop app documentation](README.md). Screen T04 of the
[interface specification](../design/ui-spec.md), sections 6.6 and 6.10; user story #114, task #283.

Home is the section of the [app shell](app-shell.md) the app opens on. It shows two rows for now:
« Continue watching » and « Recently added ». The rows of the other sections and the place of the
extension widgets come with task #284, the content that follows the active profile with task #285.

## The rows (`lib/home_section.dart`)

| Row | Read from | Enter |
|---|---|---|
| Continue watching | `GET /continue-watching`: the movies and episodes the active profile stopped in the middle of, the last saved first ([progress](../daemon/progress.md)) | Plays from the resume point |
| Recently added | `GET /movies` and `GET /series` with `sort=added_at&order=desc`, merged newest first. A series counts from its newest episode file | A movie plays from the start, a series opens its page ([series-page.md](series-page.md)) |

- Each row shows 20 posters at most (`homeRowLimit`). For « Recently added » the app asks for the 20
  newest movies and the 20 newest series, and keeps the 20 newest of the two lists.
- `HomeSection` reads both rows when it is built (at start, as Home is the first section), and again
  when a source is added or removed anywhere in the app (`SourcesChanged`, as the
  [library](library-and-player.md) does).
- Enter on « Continue watching » pushes the player with the library `media_id` of the media and its
  resume point, which libmpv uses as its start position ([playback](playback.md#starting-a-playback)).

Each row is in one of four states:

| State | When | What is shown |
|---|---|---|
| Loading | Its answer is on its way | Skeleton posters and « Loading what you were watching… » or « Loading the latest additions… », read once by the screen reader (live region) |
| Empty | Nothing to show | One sentence that says what will appear there and how: « Nothing to continue yet: a movie or an episode stopped before its end shows here. », « The library is empty: add a source in Settings, and its movies and series show here. » |
| Error | The daemon cannot be reached or refuses | The alert of the library (red edge, icon, title): « Continue watching cannot be shown », the daemon's message, « Retry » |
| Posters | At least one item | The count (« 3 items ») next to the title, then the posters |

Before the TV chose a profile, `GET /continue-watching` answers `409` `no_active_profile`: the row
then says « No profile is chosen yet: once one is, what it stopped in the middle shows here. »
instead of an error. The client keeps the `code` of the daemon's answer in `DaemonException` for that.

## A row (`lib/poster_row.dart`)

`PosterRow` shows a `RowContent` (`RowLoading`, `RowEmpty`, `RowFailed` or `RowPosters`) under its
title.

- **Layout** (ui-spec 6.6 and 6.10): the title, a heading, and the count; then the posters, 180 × 246
  and 24 apart, in a strip that leaves 24 around them for the ring of a grown poster. A row holds 20
  posters at most, so they are all built: the next one is always there for the arrows.
- **A poster** is the poster of the grids (`Poster` and `PosterCell` in `lib/poster_grid.dart`) at
  the size of a row. A poster of « Continue watching » has a bar for the part watched: 6 high, in the
  accent colour on white at 20 %, 14 from the sides and 12 from the bottom, with the title above it.
- **Scrolling**: when a poster gets the focus, its strip scrolls sideways just enough to show it with
  its ring, then the screen scrolls to show its whole row, title included; both in 200 ms, at once
  when animations are off.

## Keys

| Key | Effect |
|---|---|
| Left, Right | The previous or next poster of the row. Left from the first one goes to the menu; Right on the last one keeps the focus. |
| Up, Down | The row above or below that has something to focus (a poster, or « Retry »), on the element it had focused last, or its first one. A loading or empty row is skipped. On the first and last rows, the focus stays. |
| Enter | Opens the poster (see the table above), or « Retry ». |
| Back | The menu, on the Home entry (the app shell). |

- `HomeSection` handles the arrows itself: the default move of Flutter looks at the whole section, so
  from the first poster of a row it could jump to a poster scrolled out of view in another row. A
  `Focus` node around each row tells which row has the focus.
- **Initial focus**: once both rows are read, the first row that has something to focus gets it,
  on its first poster, or on « Retry » when it could not be read. Until then, the focus stays on the
  Home entry of the menu; the app shell lets this late focus in only while the user stays on that
  entry ([app-shell.md](app-shell.md#how-it-works)).
- **Retry** keeps the alert on screen until the answer. When the focus was in the row, it stays
  there: on the first poster once the row is read. Left to Flutter, it would go back to the element
  focused before « Retry », in the other row.

## Screen reader

- « Home » is the heading of level 1 of the section, each row title a heading of level 2.
- Each poster is a button named « title, year, kind or episode, state, position »:
  - « Demo Show, 2019, season 1 episode 1, Pilot, in progress, 1 hour 32 minutes left, 1 of 2 »;
  - « Spring, movie, in progress, 9 minutes left, 2 of 2 » (no year);
  - « Spring, movie, 1 of 3 », « Demo Show, 2019, series, 2 of 3 » in « Recently added ».
- The kind is spoken because « Recently added » mixes movies and series, which the type icon shows on
  screen. The time left is rounded up to the minute; « in progress » comes alone when the player
  reported no duration.
- The built-in speech synthesis reads the same label when a poster gets the focus.

## Tests

`test/home_section_test.dart` (13 widget tests), with the fake client of `test/fake_client.dart` on the
TV canvas: both rows filled, newest first, with their counts and the bars; the initial focus and the
spoken labels; an empty « Continue watching », and no active profile; an empty library, which leaves
the focus on the menu; the rows waiting for each other before the initial focus; Left, Right, Up and
Down with the memory of each row, the edges and the menu; a short window where Up and Down show the
whole row; an empty row skipped; an error, Retry reached with Up and Down, and the focus kept in the
row after it; Enter on each kind of poster, with the start position; 20 posters at most, with the
focused one in view; the speech synthesis.

## Limits

Listed in [known-limits.md](known-limits.md#home-screen).
