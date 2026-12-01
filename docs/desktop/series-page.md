# Desktop app: series page

Part of the [desktop app documentation](README.md). Screen T08 of the
[interface specification](../design/ui-spec.md); user story #115, task #287.

Enter on a poster of the Series grid ([library](library-and-player.md)) opens the page of the series
(`lib/series_page.dart`, `SeriesPage`): the user chooses a season, then an episode.

## What it shows

- The title (a heading of level 1), then « 2019 · 2 seasons » and the synopsis (3 lines at most,
  800 wide). The title and the year of the poster show at once; the rest comes with
  `GET /series/{id}`.
- **The seasons**, as chips (ui-spec 6.7), in the order of their numbers, with the specials
  (season 0) last: the daemon lists them first. A season is named after its TMDB title, else
  « Season 2 », or « Specials » for season 0. The chosen chip has a fill, a check icon and a bold
  label. A series with a single season (regular or specials) shows no chips: its episodes come at
  once.
- **The episodes** of the chosen season (`GET /seasons/{id}/episodes`, every page), one row each
  (ui-spec 6.8): « Episode 2 · The title », or « Episode 2 » without a title, and the synopsis
  under it (2 lines at most). A row fills the width of the list (1048), so its ring is drawn
  6 px around it.
- The TMDB notice at the bottom when the series or its episodes carry TMDB data.

The first season is chosen when the page opens. The episodes of a season are read once, when it is
chosen for the first time.

## Keys

| Where | Key | Effect |
|---|---|---|
| Episodes | Up, Down | Previous or next episode. Up on the first one goes to the chosen season, not to the chip closest to the middle of the row (the default move). |
| Episodes | Enter (or a click) | Plays the episode |
| Seasons | Left, Right | Previous or next chip |
| Seasons | Enter | Chooses the season: its episodes replace the list, the focus stays on the chip |
| Seasons | Down | The first episode |
| Anywhere | Back | Closes the page: the focus goes back to the poster of the series in the grid |

The first episode has the focus when the page opens. After the player, the focus is back on the
episode that was played.

## Playing an episode

Enter pushes the player with the stream URL of the episode and a `NowPlaying` of kind `episode` that
carries its library `media_id`, titled « Demo Show · S1 E2 · The title » ([playback](playback.md)).
The shell does it (`AppShell._play`), as for a movie.

## States

- While the series or a season loads: « Loading the seasons… » or « Loading the episodes… », read
  once by the screen reader (live region).
- When the series cannot be read: an alert (`ErrorAlert`) « The series cannot be shown » with the
  daemon's message, « Retry » (focused) and « Back ». When a season cannot be read: « The episodes
  cannot be shown » with « Retry »; the other seasons can still be chosen.

## Screen reader

- An episode is a button named with its number and its title: « Episode 2, The title ».
- A season chip is a button with its name and the selected state.
- The built-in speech synthesis reads the episode or the chip that gets the focus (« Season 1,
  selected » for the chosen one).

## Tests

`test/series_page_test.dart`, with the fake client of `test/fake_client.dart` on the TV canvas: the
page and the order of the seasons, the first episode focused; Up to the chosen season and the
change of season, each season asked once; a single season and specials only, without chips; Back to
the poster it came from; the row as wide as its ring; Enter on an episode, and Back from the player
to it; the speech synthesis;
the series and the season that cannot be read. `test/daemon_client_test.dart` checks the two routes,
the episodes read page after page.

## Limits

The `shortcut:` of `SeriesPage`: the rows have no state yet (in progress, watched) and the focus
starts on the first episode rather than the one to continue, both waiting for the progress of the
catalogue (#296, #289); the runtime of an episode is not in the catalogue; the page covers the menu of
the app shell. See [known-limits.md](known-limits.md).
