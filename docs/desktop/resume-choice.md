# Desktop app: Resume or Start over

Part of the [desktop app documentation](README.md). User story #123, task #297: « on start, choice
between Resume and Start over ».

A movie or an episode the active profile stopped in the middle of has a resume point, saved by the
daemon ([progress](../daemon/progress.md)). Every way of starting it offers to resume it or to start it
over; an item without a resume point starts from the beginning, without a question.

## Where the choice is offered

| Started from | Without a resume point | With a resume point |
|---|---|---|
| The page of a movie ([detail-pages.md](detail-pages.md#the-movie-page-moviepage)) | « Play » | Two buttons on the page: « Resume » and « Start over » |
| An episode of a series page ([series-page.md](series-page.md)) | Plays from the beginning | The resume dialog |
| « Continue watching » on Home ([home-screen.md](home-screen.md)) | (never: every item there has one) | The resume dialog |

« Without a resume point » covers an item never played, an item stopped in its first 30 seconds,
and an item watched to its end: past 90 % the daemon marks it watched and clears its point (the
rules of [progress](../daemon/progress.md)). An item watched and stopped in the middle again has a
point again, so it asks.

A movie poster in a grid or in another row of Home opens the movie page, which offers the two
buttons: it never asks with the dialog. A play command sent by the phone is not a library item and
always starts from the beginning ([playback.md](playback.md)).

## The resume dialog (`lib/resume_dialog.dart`)

`chooseStart(context, title:, progress:)` returns where to start: the beginning at once without a
resume point, else what the person chose in `ResumeDialog`, or null when they closed it (nothing
plays). The page that called it then pushes the player from that position (`PlayerPage.start`,
given to libmpv as its start option).

The dialog follows ui-spec 6.11, over the background at 70 %:

- the title of the item (« Demo Show · S1 E1 · Pilot »);
- a line that says where it stopped: « Stopped at 30 min · 1 h 32 left » (without the time left when
  the player reported no duration);
- « Cancel » at the left, then « Start over » and « Resume » (primary) at the right.

| Key | Effect |
|---|---|
| (at start) | The focus is on « Resume » |
| Left, Right | Moves between the three buttons; the focus stays in the dialog |
| Enter on « Resume » | Closes the dialog, plays from the resume point |
| Enter on « Start over » | Closes the dialog, plays from the beginning |
| Enter on « Cancel », Back | Closes the dialog without playing; the focus goes back to the poster or the episode |
| Enter held | Opens the dialog only: its repeats are dropped there, so choosing takes a new press |

When the player closes, the focus is back on the poster or the episode it was started from.

## Reading the screen again

The screens below the player read the progress again when a page above them closes (the
`RouteObserver` of `SalonApp`, `didPopNext`). The observer only follows pages
(`RouteObserver<PageRoute<void>>`), not dialogs: closing this dialog, or any other, changes no
progress, and reading Home again at that moment lost the element it was giving the focus back to.

Home also reads its rows again on its own: when an index ends or a source changes. While the dialog
is open, such a reading waits: it runs once the dialog is closed and the focus is back on the poster,
so the row keeps the focus as when it is read with the focus in it ([home-screen.md](home-screen.md)).
After « Resume » or « Start over », the reading on the player's close covers it.

## Screen reader and speech

- The dialog is a route named by its title, a heading: the screen reader reads the title once,
  first, then the line under it and the focused button.
- « Resume » is named with its position: « Resume at 30 minutes », as on the movie page
  (`spokenResume` in `lib/watch_marks.dart`). The other buttons are named with their label.
- The line under the title is read in words: « Stopped at 30 minutes, 1 hour 32 minutes left ».
- The [built-in speech](screen-reader-check.md#built-in-speech-synthesis) reads the title with « Resume » when the dialog opens (« Demo Show · S1 E1 ·
  Pilot. Resume at 30 minutes, button »), then each button that gets the focus.

## Tests

`test/resume_dialog_test.dart`, with the fake client of `test/fake_client.dart` on the TV canvas and
a fake player page (`SalonApp(playerBuilder:)`) that writes the position it was started at:

- from « Continue watching »: the dialog, its title and line, « Resume » focused and named with its
  position, and Enter that plays at 1800 s;
- « Start over » that plays at 0 s;
- « Cancel » and Back that play nothing and give the focus back to the poster;
- Enter held on the poster, which opens the dialog without choosing in it;
- a source that changes while the dialog is open: Home reads its rows once the dialog is closed,
  and the focus stays in the row;
- the route named by the title, read once, the built-in speech, no overflow at 150 % text, the contrast of
  its text on its box;
- on a series page: an episode never played and an episode watched play at 0 s without a dialog;
  an episode stopped in the middle asks, and « Start over » plays it at 0 s.

`test/home_section_test.dart` and `test/series_page_test.dart` go through « Resume » where they
resume an item; `test/detail_page_test.dart` covers the two buttons of the movie page.

## Limits

- The buttons are 68 high, the standard height, not the 64 of ui-spec 6.11 for a dialog, as in the
  profile menu; the measures are canvas pixels, not scaled to the screen (#174).
- The line under the title uses Flutter's `bodyLarge`, not Body small 24 of ui-spec 6.11: until the
  type scale comes with the default theme (#174), Flutter's `bodySmall` is 12, as on the detail page.
- The phone cannot choose: a playback it starts carries only a URL, with no resume point.
- The manual check of #297 (stop a film after ten minutes, come back, « Resume » lands within a few
  seconds of that point) is done on the real app with the daemon, not in the widget tests.

See [known-limits.md](known-limits.md).
