# Desktop app: home screen

Part of the [desktop app documentation](README.md). Screen T04 of the
[interface specification](../design/ui-spec.md), sections 6.6 and 6.10; user story #114, tasks #283,
#284 and #285.

Home is the section of the [app shell](app-shell.md) the app opens on. The theme orders its rows and
may hide some (`home.rows` of the [theme format](../design/theme-format.md#home-rows)); both shipped
themes show the seven rows, in this order: « Continue watching », « Recently added », then one row per section: Movies, Series, Music,
Podcasts and Extensions. The [cards of the extensions](#the-widget-slot) stand between « Recently
added » and Movies. « Continue watching » is the one of the active profile, shown in the
header of the [app shell](app-shell.md#how-it-works).

## The rows (`lib/home_section.dart`)

| Row | Read from | Enter |
|---|---|---|
| Continue watching | `GET /continue-watching`: the movies and episodes the active profile stopped in the middle of, the last saved first ([progress](../daemon/progress.md)) | Asks « Resume » or « Start over », then plays from there ([resume-choice.md](resume-choice.md)) |
| Recently added | `GET /movies` and `GET /series` with `sort=added_at&order=desc`, merged newest first. A series counts from its newest episode file | A movie opens its page ([detail-pages.md](detail-pages.md)), a series too ([series-page.md](series-page.md)) |
| Movies, Series | `GET /movies` or `GET /series` by title: the first ones of the section, in its order, then the entry « All movies » or « All series » | A movie or a series opens its page; the entry opens the section |
| Music, Podcasts, Extensions | Nothing: Music and Podcasts are not built yet, and no extension draws on Home yet | « Open Music », « Open Podcasts », « Open Extensions » open the section, as its menu entry does |

- Each row shows 20 posters at most (`homeRowLimit`). For « Recently added » the app asks for the 20
  newest movies and the 20 newest series, and keeps the 20 newest of the two lists.
- The count next to the title of Movies and Series is the total of the section (« 120 items »); in
  the other rows, the number of posters shown.
- The TMDB notice is under the rows, always in view, when one of them carries TMDB data: at the end of
  the rows nothing would take the focus, so the arrows would never scroll to it.
- An entry opens its section through the app shell, as Enter on its menu entry does: the menu marks
  it as open and the focus goes into it. Back goes to its menu entry, then to Home, on the entry.
- `HomeSection` reads its rows when it is built (at start, as Home is the first section). It reads
  them again in the cases of [Reading again](#reading-again).
- Enter on « Continue watching » opens the resume dialog; « Resume » pushes the player with the
  library `media_id` of the media and its resume point, which libmpv uses as its start position
  ([playback](playback.md#starting-a-playback)), « Start over » with 0.

## Reading again

Every row starts as « Loading ». A row read again keeps what it shows until its answer (posters, an
empty state or the alert), so nothing flickers and the focus stays where it is.

| When | What is read again | How the app knows |
|---|---|---|
| The active profile changes | Every row | The shell gets another profile from « Who is watching? », opened by the profile menu of the header ([profiles.md](profiles.md#switching-profile-from-the-app)), and gives its id to `HomeSection` |
| The sources page closes, or a source is added from a grid | Every row, at once | `SourcesChanged`, as the [library](library-and-player.md) does |
| An index started there ends, then the enrichment that follows it | Every row, once more at each end | Their progress (`GET /sources/{id}/index`) is read every second while they run: the items reach the catalogue at the end of the index, their posters at the end of the enrichment |
| A page above Home closes: the player, from Home or from a command of the phone, and also a detail page, the sources page; not a dialog, which changes no progress | Every row | The `RouteObserver` of `SalonApp` (`didPopNext`), which follows pages only: the player may have saved a new resume point or marked a media watched, which the marks of every row show ([watch-marks.md](watch-marks.md)) |
| « Retry » | Its row | The alert stays until the answer |
| Home is shown again: opened from the menu or from another section | The [cards of the extensions](#the-widget-slot) | The app shell stops the tickers of the sections it hides (`TickerMode`); Home reads the cards when its own start again |
| The card of an extension changes while Home is in sight | The cards | The daemon says so ([`widget.changed`](daemon-connection.md#what-changes-on-the-daemon-libevent_linkdart)) |
| A button of a card runs | The cards | The daemon answers once it asked the extension for its new card |

When the new content takes away the focused element (« Retry », or a poster that left « Continue
watching »), the focus goes to the element the row focused last, or its first one. Left to Flutter,
it would go back to the element focused before, in another row.

## States

Each row is in one of four states:

| State | When | What is shown |
|---|---|---|
| Loading | Its answer is on its way | Skeleton posters and « Loading what you were watching… » or « Loading the latest additions… », read once by the screen reader (live region) |
| Empty | Nothing to show | One sentence that says what will appear there and how: « Nothing to continue yet: a movie or an episode stopped before its end shows here. », « The library is empty: add a source in Settings, and its movies and series show here. », « No movies yet: add a source that holds some in Settings, and they show here. », « No music yet: the albums and artists of your sources show here once DVL plays music. ». The rows of the sections add their entry under it (« Open Movies ») |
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
- **The entry of a section** (`RowLink`): after the last poster, a tile of the size of a poster with
  the icon of the section and its label; in an empty row, a button under the sentence, with the
  same room around it as the posters, for its ring.
- **A poster** is the poster of the grids ([its image and its
  gradient](library-and-player.md#a-poster), `Poster` and `PosterCell` in `lib/poster_grid.dart`) at
  the size of a row. An episode of « Continue watching » shows the poster of its series. A poster of « Continue watching » has a bar for the part watched: 6 high, in the
  accent colour on white at 20 %, 14 from the sides and 12 from the bottom, with the title above it.
- **Scrolling**: when a poster gets the focus, its strip scrolls sideways just enough to show it with
  its ring, then the screen scrolls to show its whole row, title included; both in 200 ms, at once
  when animations are off. The button of a row without posters (« Open Music », « Retry ») shows its row
  the same way.

## Keys

| Key | Effect |
|---|---|
| Left, Right | The previous or next element of the row: its posters, then its entry. Left from the first one goes to the menu; Right on the last one keeps the focus. |
| Up, Down | The row above or below that has something to focus (a poster, an entry, or « Retry »), on the element it had focused last, or its first one. A row with nothing to focus (loading, or an empty « Continue watching ») is skipped. On the first and last rows, the focus stays. |
| Enter | Opens the poster or the section (see the table above), or « Retry ». |
| Back | The menu, on the Home entry (the app shell). |

- `HomeSection` handles the arrows itself: the default move of Flutter looks at the whole section, so
  from the first poster of a row it could jump to a poster scrolled out of view in another row. A
  `Focus` node around each row tells which row has the focus.
- **Initial focus**: once every row is read, the first row that has a poster gets it, on its first
  poster, or a row that could not be read, on « Retry ». The entries do not count: with no poster at
  all (an empty library), the focus stays on the Home entry of the menu. Until the rows are read
  once, nothing in Home takes the focus (`ExcludeFocus`), or the entries of Music, Podcasts and
  Extensions, there from the start, would take it first. The app shell lets this late focus in only
  while the user stays on the Home entry ([app-shell.md](app-shell.md#how-it-works)).
- **Retry** keeps the alert on screen until the answer; the focus stays in the row
  ([Reading again](#reading-again)).

## Screen reader

- « Home » is the heading of level 1 of the section, each row title a heading of level 2.
- Each poster is a button named « title, year, kind or episode, state, position »:
  - « Demo Show, 2019, season 1 episode 1, Pilot, in progress, 1 hour 32 minutes left, 1 of 2 »;
  - « Spring, movie, in progress, 9 minutes left, 2 of 2 » (no year);
  - « Spring, movie, 1 of 3 », « Demo Show, 2019, series, 2 of 3 » in « Recently added »;
  - « Big Buck Bunny, 2008, 1 of 2 » in Movies, as in its grid, or « Big Buck Bunny, 2008,
    watched, 1 of 2 ».
- A started or watched movie also has its badge and bar on screen, in every row
  ([watch-marks.md](watch-marks.md)).
- The entry of a section is a button named after its label (« All movies », « Open Music »).
- The kind is spoken only in « Recently added », which mixes movies and series. On screen the type icon
  shows it on a poster without an image only (ui-spec 6.6). The time left is rounded up to the minute; « in progress » comes alone when the player
  reported no duration.
- The [built-in speech](screen-reader-check.md#built-in-speech-synthesis) reads the same label, with its role, when a poster gets the focus.

## The widget slot

A theme does not move the slot: it follows « Recently added » wherever the theme puts that row, and comes
first when the theme hides it ([theme format](../design/theme-format.md#home-rows)).

The home-screen cards of the extensions that hold `widget` (ADR 0006, section 5): `GET /widgets`,
drawn by `WidgetBand` (`lib/widget_band.dart`) with the components, colours and focus ring of the
app, never markup of the extension ([daemon: widgets](../daemon/widgets.md)). Without a card nothing
is drawn (no gap), nothing is read and nothing takes the focus.

- **Place**: a band after « Recently added » (before Movies in the shipped themes), as wide as the
  content, without a title. The cards stand in the order of the daemon (the names of the extensions).
- **Size**: each card is 384 × 246 (two posters of a row and their gap wide, one poster high),
  padding 24, radius 18 (ui-spec 6.6), on `surface`. The cards stand side by side, 24 apart, and the
  band scrolls sideways like a row of posters; it starts where the posters of the rows start.
- **Blocks**, from top to bottom, one line each, cut with an ellipsis:
  - `text`: Label 26 bold for `title`, Body 26 for `body`;
  - `icon` (32, the Material icon of its [widget icon name](../design/ui-spec.md#5-icons)) and `image`
    (32, read from the daemon with the token) stand at the start of the line of the block after them;
  - `value`: its label in Body `textSecondary`, then its value and unit in Label;
  - `action`: a button 64 high with Label small 24 (ui-spec 6.2, `DvlButton(compact: true)`). The
    buttons are drawn under the other lines, so that they stay usable when the card is full.
- **Out of date** (`stale`): « Not up to date » with a history icon on the first line, in Body small
  `textSecondary`. A failed action writes « <button> did not work: <reason> » there instead, with an
  error icon, until the next action of that card works.
- **What fits**: the height of each line is known before the layout (one line of text at the text
  size of the device, 32 with an icon, 76 for a button and its gap above), so a line that does not fit
  in the 198 inside the card is left out, never cut; it stays in the spoken text. Then the buttons
  that do not fit at all are left out too. The weather example of ADR 0006 fits with its button, at
  100 % and at 150 % text.
- **Focus**: the band is a row for Up and Down, after « Recently added », with the memory of the row.
  Each card is one focus stop; Left and Right go from a card to its buttons (top to bottom), then to
  the next card; Left from the first card goes to the menu. Enter on a button runs its action
  (`POST /widgets/{id}/actions/{action}`); the focus stays on it, the card is read again, and its new
  text is announced. An answer older than the cards shown (a slower reading that was running when the
  button was pressed) is dropped. When the focused card goes (its extension was removed), the band keeps the focus;
  with no card left, the first row takes it.
- **Spoken**: a card is a list item of the list « Extension widgets », read as one text: the name of
  its extension, its blocks in order (text, the label of an icon or an image, « label value unit »),
  then « not up to date » or the failed action. Its buttons are read on their own, as buttons.

## Tests

`test/home_widgets_test.dart`: no card; two cards in their place, each block, the
spoken text; the arrows through the cards and their buttons; a button that runs, and one that fails,
also once Home is closed; a late answer that does not bring the old cards back; a card out of date; a refresh while a card has the focus, a card that goes and the last card that
goes; the cards read again when Home is shown again; a theme without « Recently added »; 150 % text.

`test/home_section_test.dart` (24 widget tests), with the fake client of `test/fake_client.dart` on the
TV canvas: the marks and spoken states of the movies in the rows; the image of every poster and the TMDB notice; both rows filled, newest first,
with their counts and the bars; the initial focus and the
spoken labels; an empty « Continue watching », and no active profile; an empty library, which leaves
the focus on the menu; the rows waiting for each other before the initial focus; Left, Right, Up and
Down with the memory of each row, the edges and the menu; a short window where Up and Down show the
whole row; an empty row skipped; an error, Retry reached with Up and Down, and the focus kept in the
row after it; Enter on each kind of poster, with the start position; 20 posters at most, with the
focused one in view; the speech synthesis; the seven rows in order, the first items of a section
with its total and its entry, and the rows of the sections not built yet; Up and Down across filled
and empty rows down to the last one; an entry that opens its section, and Back that returns to it;
the active profile in the header; another active profile, whose « Continue watching » is read; the
return from the player, started from Home or by a command of the phone, which reads « Continue
watching » again; a source changed, read at once, then when its index ends and when its enrichment ends.

## Limits

Listed in [known-limits.md](known-limits.md#home-screen).
