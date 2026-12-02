# Desktop app: series page

Part of the [desktop app documentation](README.md). Screen T08 of the
[interface specification](../design/ui-spec.md); user story #115, tasks #287, #288 and #289.

Enter on a poster of the Series grid ([library](library-and-player.md)) opens the page of the series
(`lib/series_page.dart`, `SeriesPage`): the user chooses a season, then an episode.

## What it shows

- **The header of a detail page** ([detail-pages.md](detail-pages.md)), the same as a movie's: the
  backdrop under its veils, the poster, the title (a heading of level 1), « 2019 · 2 seasons »
  followed by the genres, the age and the rating, the synopsis (3 lines at most: the episodes come
  next) or « No description available. », and the cast. The title and the year of the poster show
  at once; the rest comes with `GET /series/{id}`. A series has no state and no button of its own.
- **The seasons**, as chips (ui-spec 6.7), in the order of their numbers, with the specials
  (season 0) last: the daemon lists them first. A season is named after its TMDB title, else
  « Season 2 », or « Specials » for season 0. The chosen chip has a fill, a check icon and a bold
  label. A series with a single season (regular or specials) shows no chips: its episodes come at
  once.
- **The episodes** of the chosen season (`GET /seasons/{id}/episodes`, every page), one row each
  (ui-spec 6.8): « Episode 2 · The title », or « Episode 2 » without a title, its state (a
  « Started » badge, the bar and « 9 min left », or a « Watched » badge, see
  [watch-marks.md](watch-marks.md)), and the synopsis under it (2 lines at most). A row fills the
  width of the list (1048), so its ring is drawn 6 px around it.
- The TMDB notice at the end of the page when the series or its episodes carry TMDB data.

The whole page scrolls; Up or Down with nothing to focus that way scrolls it
([the frame](detail-pages.md#the-frame-detailframe)). The first season is chosen when the page opens.
The episodes of a season are read when it is chosen for the first time, and again, in place, when
the player closes.

## Keys

| Where | Key | Effect |
|---|---|---|
| Episodes | Up, Down | Previous or next episode. Up on the first one goes to the chosen season, not to the chip closest to the middle of the row (the default move); with no chips, it scrolls up to the header. |
| Episodes | Enter (or a click) | Plays the episode from the beginning; one with a resume point asks « Resume » or « Start over » first ([resume-choice.md](resume-choice.md)) |
| Seasons | Left, Right | Previous or next chip |
| Seasons | Enter | Chooses the season: its episodes replace the list, the focus stays on the chip |
| Seasons | Down | The first episode |
| Anywhere | Back | Closes the page: the focus goes back to the poster of the series in the grid |

When the page opens, the focus is on the episode to continue: the first one in progress, else the
first one not watched, else the first one. After the player, the focus is back on the episode that
was played, which shows its new state.

## Playing an episode

Enter pushes the player with the stream URL of the episode, from the beginning, or from the
position chosen in the resume dialog when it has a resume point, and a `NowPlaying` of kind `episode` that carries its library `media_id`, titled « Demo
Show · S1 E2 · The title » ([playback](playback.md)). The shell does it (`AppShell._play`), as for a
movie.

## States

- While the series or a season loads: « Loading the seasons… » or « Loading the episodes… », read
  once by the screen reader (live region).
- When the series cannot be read: an alert (`ErrorAlert`) « The series cannot be shown » with the
  daemon's message, « Retry » (focused) and « Back ». When a season cannot be read: « The episodes
  cannot be shown » with « Retry »; the other seasons can still be chosen.

## Screen reader

- An episode is a button named with its number, its title, its state and its place in the season:
  « Episode 2, The title, 2 of 8 », « Episode 2, The title, in progress, 9 minutes left, 2 of 8 »,
  « Episode 1, Pilot, watched, 1 of 8 ».
- A season chip is a button with its name and the selected state.
- The [built-in speech](screen-reader-check.md#built-in-speech-synthesis) reads the episode or the chip that gets the focus (« Season 1, button,
  selected » for the chosen one), after the title of the series on the way in.

## Tests

`test/series_page_test.dart`, with the fake client of `test/fake_client.dart` on the TV canvas: the
page and the order of the seasons, the first episode focused; Up to the chosen season and the
change of season, each season asked once; a single season and specials only, without chips; Back to
the poster it came from; the row as wide as its ring; Enter on an episode, and Back from the player
to it; the states of the episodes, the focus on the one to continue, Enter then « Resume », and the
season read again after the player; every episode watched; the speech synthesis; the series and the
season that cannot be read. `test/daemon_client_test.dart` checks the two routes, the episodes read
page after page.

## Limits

The `shortcut:` of `SeriesPage`: the page opens on the first season, even when the episode to
continue is in another one; the runtime of an episode is not in the catalogue. See
[known-limits.md](known-limits.md).
