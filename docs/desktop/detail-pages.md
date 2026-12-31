# Desktop app: detail pages

Part of the [desktop app documentation](README.md). Screens T06 (movie) and T08 (series) of the
[interface specification](../design/ui-spec.md); user story #115, task #288.

Enter on a movie poster, in its grid ([library](library-and-player.md)) or in a row of the
[home screen](home-screen.md), opens the page of the movie (`lib/detail_page.dart`, `MoviePage`):
the place to decide what to watch. The page of a series ([series-page.md](series-page.md)) shares
its frame and its header.

## The frame (`DetailFrame`)

- The backdrop of the item covers the whole screen, under the two veils of the home hero
  (ui-spec 6.10): from the left, the background at 92 % fading out over 1300 px; from y 560 down,
  the background fading in to 96 %. Text never sits on the bare picture. Without a backdrop, or
  when the daemon has not cached it (its image route answers 404), the plain background shows.
- The content is a column that scrolls, 96 px from the sides, as a full-screen screen. The page
  covers the menu of the app shell.
- The arrows move the focus. Up or Down with nothing to focus that way scrolls the page by half a
  screen (at once when animations are off), so a long synopsis, a long cast and the TMDB notice
  can be read with the remote.

## The header (`DetailHeader`)

From left to right and top to bottom:

- **The poster**, at the size of a grid poster (176 × 264): the large image of the daemon
  (`poster_large`, with the token), or the poster without image when there is none. Not read out:
  the title is next to it.
- **The title**, a heading of level 1.
- **A line of facts** joined with « · »: year, runtime (« 1 h 32 ») or seasons (« 2 seasons »),
  genres, age (« All ages », « 12+ ») and rating (« Rated 6.5 out of 10 »). Each fact is written:
  none is shown by a colour or an icon alone.
- **The state**, for a movie the active profile played: a « Started » badge, the progress bar and
  « 9 min left », or a « Watched » badge ([watch-marks.md](watch-marks.md)). One spoken label says
  it: « In progress, 9 minutes left », « Watched ».
- **The actions** (a movie only, see below).
- **The synopsis** (all of it for a movie, 3 lines for a series, whose episodes come next), or « No
  description available. » when TMDB gave none.
- **The cast**, under a heading of level 2 « Cast »: « Name (Part) · Name ».

The title, the year and the state of the poster show at once; the rest comes with
`GET /movies/{id}` or `GET /series/{id}` ([catalogue routes](../daemon/catalogue.md)).

The notice of the data source ends the page when the item carries metadata, with the text the daemon
gives (`attribution`, #278): the one of TMDB, or of the extension that completed the item (#465).

## The movie page (`MoviePage`)

| State of the movie | Buttons | Focus on |
|---|---|---|
| Never played, or watched | « Play » (primary) | « Play » |
| Stopped in the middle | « Resume » (primary), « Start over » | « Resume » |

- « Play » and « Start over » start the player from the beginning, « Resume » from the resume
  point. The shell pushes the player (`AppShell._play`) with the stream URL and a `NowPlaying` of
  kind `movie` that carries the library `media_id` ([playback](playback.md)).
- The buttons come from the poster, so the movie can be played before its details are read.
- When the player closes, the details are read again (the `RouteObserver` of `SalonApp`,
  `didPopNext`), in place: the state and the buttons follow, the focus stays.
- Back closes the page: the focus goes back to the poster it came from, which shows the new state
  (the grid and the home rows are read again when a page above them closes).
- An episode, or an item of « Continue watching » on Home, asks the same choice in a dialog
  ([resume-choice.md](resume-choice.md)).

A video added by an extension also shows « Video by … · Licence: … · Added by the extension … »
under the header, as plain text a screen reader reads, and plays from its website
([streaming](../daemon/streaming.md#videos-added-by-an-extension)).

## States

- While the details load: « Loading the details… », read once by the screen reader (live region).
- When they cannot be read: an alert (`ErrorAlert`) « The details cannot be shown » with the
  daemon's message and « Retry ». « Play » stays, and keeps the focus.

## A movie without metadata

A movie TMDB knows nothing of, or not looked up yet, has only what its file name gave: the page
shows the title, the year when there is one, « No description available. », no cast and no TMDB
notice; « Play » works the same. A file « to review » (no recognition rule knew its name) has no
movie row in the catalogue, so it has no page: it is listed by `GET /media?to_review=true` (#104).

## Screen reader and speech

- The title is a heading of level 1, « Cast » of level 2.
- « Resume » is named with its position: « Resume at 12 minutes ». The other buttons are named with
  their label.
- The [built-in speech](screen-reader-check.md#built-in-speech-synthesis) reads the title with the first button focused (« Big Buck Bunny. Resume at 2
  minutes, button »), then each button that gets the focus.

## Tests

`test/detail_page_test.dart`, with the fake client of `test/fake_client.dart` on the TV canvas:

- full metadata: heading, facts, synopsis, cast, the TMDB notice, « Play » focused, no state;
- no metadata: the year of the file name, « No description available. », no notice, Play plays;
- a started movie: the badge, the time left, the spoken state, « Resume » focused and named with
  its position, each button starting the player at its position;
- a watched movie: the badge and « Play »;
- back from the player: the details read again; Back to the poster, whose label says « watched »;
- a long synopsis and a long cast at 150 % text: no overflow, and Down scrolls to the TMDB notice
  and Up back to « Play »;
- details that cannot be read: the alert, Play still there, Retry;
- the built-in speech.

`test/daemon_client_test.dart` reads a `GET /movies/{id}` answer.

## Limits

- The poster is 176 × 264 (a grid poster): ui-spec gives no size for the poster of a detail page.
- The veils are those of ui-spec 6.10; the contrast of the text over a bright backdrop was not
  measured on screen.
- Down past the last button scrolls the page without moving the focus: after a long scroll the
  focused button can be out of view, until Up brings it back.

See [known-limits.md](known-limits.md).
