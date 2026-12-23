# Desktop app: known limits

Part of the [desktop app documentation](README.md).

Notes written in the code (`shortcut:`):

- `pubspec.yaml`: `media_kit_video` is overridden by an unmerged fork pinned to a commit
  ([media-kit#1466](https://github.com/media-kit/media-kit/pull/1466)), without which Linux draws
  the video on the CPU. Remove it once a release contains the fix ([playback-measurements.md](playback-measurements.md)).
- `poster_grid.dart` (`Poster`): without an image every item has the same gradient, without the item
  colour and the « motif » circle of ui-spec 6.6 ([default-theme.md](default-theme.md#known-limits)).
- `watch_marks.dart` (`WatchState`): the badge says « Started » where ui-spec has « En cours »: in
  English, « In progress » does not fit a poster at the size of the spec. The spoken label says
  « in progress » ([watch-marks.md](watch-marks.md)).
- `poster_grid.dart` (`_Gradient`): the gradients of a poster are images made at the size of the
  canvas and stretched with the layout, so on a screen at pixel ratio 2 (a 4K TV scaled) they are
  drawn from a half-size image; a gradient that smooth shows no difference, not checked on such a
  screen. The scrolling of 1000 posters was measured on Windows only
  ([grid-measurements.md](grid-measurements.md)): to measure again on Linux.
- `series_page.dart`: the page opens on the first season, even when the episode to continue is in
  another one. The runtime of an episode is not in the catalogue ([series-page.md](series-page.md)).
- `detail_page.dart`: the pages cover the menu of the app shell.

Limits found by reading the code (not marked in the code yet):

- The thumbnails of the daemon are 185 px wide (TMDB `w185`): on a 4K screen a poster is drawn about
  350 px wide, from an image enlarged twice. The large image (780 px) would be sharp, for about
  four times the memory.
- Playback started by a daemon `play` command opens the URL the daemon sent, without the Bearer
  header (only playback started from the library sends it). If the daemon sends its own stream
  route, it will answer 401 until `PlayerPage` gets the headers there too.
- The streaming route and libmpv with the header were run together by hand on one machine: seeks in a
  1.4 GB file resume in under 0.8 s ([seek-measurements.md](seek-measurements.md)). That was on loopback
  only, not over Wi-Fi or a real NAS, and the tests still only check the URL and the headers the client builds.
- No playback resume: the app reports what plays and where it stops, but the daemon does not store
  it durably yet (#296).
- Playback errors (see [playback.md](playback.md#when-a-media-cannot-be-played)):
  only an error before libmpv opened the media is shown. A truncated file, or a stream cut in the
  middle, ends as if the media ended (back to the library, reported `ended`), without a message. A
  file libmpv can open but whose codec it cannot decode at all gives no message either (the sound
  without the picture, or nothing). The cause is
  found by asking the URL again, so the message can come up to 5 s after libmpv gave up when the
  server takes no connection, and about 10 s after it for a share that does not answer (the daemon
  waits 10 s for it before its `502`; the app waits up to 15 s for an answer). An error that came
  before the media started playing (never seen) is shown but not reported to the daemon.
- A daemon that already runs without `MEDIAD_LOCAL_TOKEN` in the app environment cannot be used: the
  error screen says that it refuses our token (it is checked once, on `GET /sources`), and the
  player channel retries silently.
- Settings has two sections, « Devices and remote » and « Sources »; its own limits are in
  [settings.md](settings.md#known-limits).
- `sources_page.dart` (`shortcut:`): the sources page is a page of its own opened from the Sources tab
  of Settings and from the empty and error states of a grid, not yet the « Sources » screen of the
  administration (T30).
- The cards and Material buttons of the sources page and the folder picker show the focus as a
  stroke of the ring's width on their edge, not the ring 6 px away of the spec.
- A local source is named after its folder; there is no field to rename it, nor to name a share
  (named after its host).
- `DaemonLauncher` shortcuts (also noted in the code): only a loopback daemon is started;
  `MEDIAD_COMMAND` is split on spaces, so a path with spaces needs a wrapper script (the bundled
  `mediad` next to the app is not split, so an install folder with a space works); the default
  `uv run` command is relative to the working directory; an app killed from the outside (not through
  the window) leaves the daemon it started running, and the next start reuses it.
- Closing the window is the only exit path checked. The exit hook gives up after 5 s (closing the
  link and stopping the daemon). `stop()` with the default `uv run` command was checked by hand on
  Windows: the daemon quit cleanly about 0.6 s after its stdin closed, with its mDNS goodbye, and was
  not killed. Not checked with `mediad.exe` nor on Linux.
- Restart after a crash: checked by hand once on Windows with the default `uv run` command (the
  Python process killed with `taskkill /F`: a new daemon process answered, `GET /sources` was
  accepted with the new token and the player channel reconnected 2 s after), not on Linux, not with
  `mediad.exe`. NVDA reads the notice, twice ([screen-reader-check.md](screen-reader-check.md)).
  Killing only `uv.exe` may leave its Python child holding the port: the restarts then fail with a
  message that names the port, as the child refuses the new token.
- A reused daemon that stopped is reported about 6 s later (three missed checks, 2 s apart), and a
  daemon of ours that hangs without exiting is not detected (only its exit is watched). A video that
  was playing is closed by a restart, not resumed.
- The startup error tells the exit codes `2` and `1` apart, but `1` is also the code of any
  uncaught Python error (and `uv` uses `2` for its own errors): the quoted last line is then the
  real reason.
- A command is not acknowledged: the daemon answers `200` once the message is sent, not once the
  player obeyed it.
- The tracks and the selection read from libmpv (`aid`, `sid`) and the commands from the phone are
  covered by tests with fakes; they have not been checked by hand yet with a media of several audio
  and subtitle tracks.
- A response that is not JSON, or does not have the expected shape, is not turned into a
  `DaemonException`: a library section only catches that type, so it can stay in its loading state.
- The grids read the catalogue when their section is first opened, after a source is added, removed or
  scanned again in the app, and when an index or an enrichment they saw running ends. An index started
  elsewhere (with another client of the daemon) shows at the next of these; there is no refresh key.
- Sources page: nothing says which files were not found on TMDB, and the state of a run that could not
  reach TMDB is lost when the daemon restarts (a missing token is still told). The TMDB token cannot be
  typed in the app ([how to set it](../user/film-information.md)). A source is never scanned on a
  schedule.
- Automatic hiding of the player overlay:
  - Windows reports neither a screen reader nor the animation setting to Flutter, and Linux only the
    animation setting. A screen reader is therefore guessed from the semantics, which Flutter turns on
    when an assistive technology first asks for them and never turns off: another accessibility tool
    (a magnifier, some automation tools) also keeps the overlay from hiding, and it stays so after the
    screen reader quits. With NVDA running it was not checked by hand.
  - On Windows the animation setting of the system is not followed, for the reason above: only
    « Reduce animations » of DVL ([settings.md](settings.md#reduce-animations)) stops the fade and the
    automatic hiding there.
  - « Loading » is libmpv's `buffering`: a stream that buffers again during the playback brings the
    overlay back. The mouse cursor stays visible over a hidden overlay.
  - Checked by the widget tests only, not by hand with a real video.
- Player overlay (`lib/player_page.dart`): the clock and
  end time of the specification (« 20:45 · ends at 20:54 ») are not there; its
  buttons show the focus as a `playerText` stroke of the ring's width on their edge, not 6 px away
  (the seek bar has the ring 6 px away). The volume is kept while the app runs, not across restarts. Mute sets the libmpv volume to 0.
- Track panel (`lib/track_panel.dart`, [track-panel.md](track-panel.md)):
  - `shortcut:` the language names cover about thirty common ISO 639 codes; any other code is written
    as it is in the file.
  - The `visual-impaired` flag was found in the bundled libmpv (Windows build of 2023-09-24), but no
    file with that flag was played by hand: that mark is checked by widget tests only. The rest of the
    panel was checked by hand on Windows on 2026-12-05, with `test5.mkv` (audio and embedded subtitle
    tracks, delay) and Tears of Steel (its two `.srt` files).
  - « External file » compares the words of the rows (#452): a subtitle file whose language is unknown
    is written with its file name, so it never gets it, even when a track of the media is the same.
  - A subtitle file loaded once stays in libmpv's track list, so the phone sees it among the tracks
    of the media, under its file name.
  - The subtitle style of a file (`.ass` colours and positions) is not kept: `PlayerSubtitles` draws
    the text lines in the style of the profile.
  - The raised position of the subtitles is computed for 100 % text: at 150 % the times under the
    seek bar are taller and the subtitles may touch the bar.
  - The subtitle style (#377) was checked by hand on a computer screen, not on a TV. A style saved from another client is applied when the profile is
    chosen again, like the theme (the app does not listen to `/ws/events` yet). The delay changed in
    the panel is for the video that plays only, on purpose.
  - The preview of « Subtitles » in Settings is under the rows and takes no focus, so the arrows do not
    scroll to it: from a rendering at 1080p, it fits at 100 %, and only its first line shows at 200 %.
  - While the overlay is shown, its bottom veil is drawn over the subtitles, so their text is dimmed.
  - The phone has no Menu key: from the phone the panel is reached with the arrows; the phone picks a
    track itself through #358.
- Linux was checked on one machine only (Intel GPU, Hyprland): the 4K bench, and the app with the
  daemon it starts, the library, playback through the stream route, pairing and closing
  ([playback-measurements.md](playback-measurements.md)). On Windows the 4K playback uses
  `d3d11va-copy` (about 42 % of one core): the zero-copy `d3d11va` falls back to software decoding with
  media_kit's ANGLE output, for a reason not investigated.
- Full screen was checked on Windows only; there is no key to leave it (Alt+F4 closes the app).
- Only the cards grow on focus: the buttons get the thick outline without growing.
- The focus look is designed for 3 m but was not checked from a sofa: the keyboard navigation is
  covered by widget tests, not by a hand check on a TV.
- Back on the Home entry of the menu does nothing: « Quit DVL? » is only asked on « Who is
  watching? », the first screen ([profiles.md](profiles.md)).
- Screen reader: checked with NVDA on Windows and Orca on Linux (list titles only), and NVDA must be
  started before the app ([screen-reader-check.md](screen-reader-check.md)).
- Built-in speech ([screen-reader-check.md](screen-reader-check.md#built-in-speech-synthesis)):
  `shortcut:` on Linux it starts one `spd-say` process per sentence and needs speech-dispatcher
  installed (without it, the app stays silent and logs it); on Windows the first sentence waits for
  PowerShell to start (about a second). It asks for an English voice (Microsoft Zira on the French
  Windows 11 it was checked on; on Linux, whatever the speech-dispatcher modules offer) and keeps
  the default voice of the system, whatever its language, when there is none. It reads the screen
  title only when the focus enters a page, a dialog or a section, not a region inside them. It
  reads an element when the focus reaches it, not when its state changes under the focus: Enter on
  a chip (« Show the password », what a share holds) is silent, where a screen reader may say the
  new state. Heard through the app on Windows only, not on Linux (#399).
- At 150 % text, the tab list of Settings overflows its bottom by 69 px in the widget tests, whose
  font draws each letter as a square; not checked on a screen (found by #451, already on `dev`).
- Voice, speed and volume of the built-in speech (#450): on Windows, only the voices `System.Speech`
  lists (not the newer ones such as Mark); the speeds and volumes were checked by the silent test of
  the voice process, not by ear on each voice. On Linux, **nothing was run**: the `spd-say` options,
  the format of its list of voices and the rates of each speed come from its manual and from the
  espeak-ng module, and the list may be long (each module lists its own voices). 100 % gives no
  `--volume`, so it stays the volume of the system even when speech-dispatcher is set up otherwise.
- At 150 % text, the menu of the app shell overflows the bottom of a 1080 px screen (found by the
  test of the detail page, which checks its page alone).
- Detail pages ([detail-pages.md](detail-pages.md)): the poster is 176 × 264, as in a grid, since
  ui-spec gives no size for it; the contrast of the text over a bright backdrop, under the veils of
  ui-spec 6.10, was not measured on screen; Down past the last button scrolls the page without
  moving the focus, so the focused button can be out of view until Up brings it back.

## Device settings

- `device_settings.dart` (`shortcut:`): `device.json` is written in place, not through a temporary file:
  a crash in the middle of a save loses the settings of the device, and the app starts with the defaults
  ([settings.md](settings.md)).

## Animations

With « Reduce animations » ([default-theme.md](default-theme.md#motion)), a few things are still not
instant, and Flutter has no setting for them. A tooltip fades in over 150 ms and out over 75 ms, without
moving; it only opens with the mouse or a long press, never with the keys. In a text field, the cursor
blinks once per second, the edge takes 167 ms to change colour when the field gets or loses the focus,
and an error message under it fades in and slides by a quarter of its height, in 167 ms too.

The setting was checked in the real app on Windows on 2026-12-14 (page changes, the grid, a restart), by
counting the pictures drawn after a key. Not on Linux, nor on a TV, nor over a film that plays.

## Home screen

Notes written in the code (`shortcut:`):

- `home_section.dart`: the daemon publishes no event for the end of an index nor for a profile
  change, so Home follows the progress of the index and of the enrichment itself (one reading per second while it runs), and
  only after a source changed in the app: an index running when the app starts is not followed.
- `resume_dialog.dart`: the buttons of the resume dialog are 68 high, not the 64 of a dialog
  ([resume-choice.md](resume-choice.md)).
- `home_section.dart`: a screen title « Home » stands where the hero of ui-spec 6.10 goes (backdrop,
  « Resume » and « Start over »); no task builds the hero yet.
- `home_section.dart`: the cards of the extensions are read when Home is shown and after one of their
  actions, not when the daemon publishes `widget.changed`: the app listens to no event of
  `/ws/events` yet (#475). A card that changes while Home stays on screen (its refresh, a change of
  its settings) shows at the next reading ([home-screen.md](home-screen.md#the-widget-slot)).
- `home_section.dart`: a daemon that does not answer `GET /widgets` is not said on screen; the cards
  shown stay.

Limits found by reading the code:

- The count of « Continue watching » and « Recently added » is the number of their posters (20 at
  most), not the total the daemon knows; Movies and Series show the total of the section.
- The rows of Music and Podcasts lead to sections that only say « Not available yet »; the row of
  Extensions leads to the list of the installed extensions ([extensions.md](extensions.md)).
- The posters of a row start 24 px right of its title: the strip leaves room for the ring, as the
  grid does.
- The rows were checked in the semantics tree of the widget tests, not with NVDA or Orca.

## Themes

Notes written in the code (`shortcut:`), details in [themes.md](themes.md#known-limits):

- The user text size of the specification (100, 125 or 150 % in Settings) is not built: only the
  system text size applies ([default-theme.md](default-theme.md#known-limits)).
- `theme.dart` (`DvlTheme.hero`): read from the theme file, but the hero is not built.

Limits found by reading the code:

- A theme changed from another client is applied only when the profile is chosen again: the app does
  not listen to `/ws/events` yet.

## Profiles

[profiles.md](profiles.md), user story #130.

- `profile_form.dart` (`shortcut:`): the name is typed in a plain text field, so it needs a physical
  keyboard. The on-screen keyboard driven by the arrows comes with #117.
- The form has no tab of its own in the settings for the parental control (T25 of the mockup): it is in
  the profile form only, as decided by the product owner on 9 December 2026.
- A profile changed from elsewhere (the API) while the TV is in the app is seen by the TV only at the
  next choice of a profile. What the TV shows meanwhile may be out of date, but the daemon already
  refuses to play what the active profile cannot see.
- The specification gives the option rows of the profile menu a width of 528, which does not fit in
  its 560 wide box with a padding of 32: the rows take the 496 left. It gives no gap between the
  avatar and the name, nor between the rows: the menu reuses those of the header chip (12) and of
  the menu entries (12).
- The interface specification draws no code box for screen T02: a box is 68 high (a button) with the
  radius 14 of an option row of the profile menu, and the gap of 20 between two buttons.
- The chip is reached with Up from the first menu entry, or with Tab; Up from the top of a section
  does not reach it.
- « Who is watching? » opened from the profile menu goes back to the app with Back even in the
  manage mode, where the first screen leaves the manage mode first.
- The interface specification gives no measures for screen T01: the cards use the existing
  `FocusableCard` (an outline of the ring's width, not the ring 6 px away of the spec), a 96 avatar
  and a 180 wide content (a poster in a row) and English texts, like the other screens.
- After a restart of the daemon the app goes back to « Who is watching? », with the focus on the
  active profile, even from a section of the app shell.
- A play command sent by the phone while « Who is watching? » is shown opens the player above it,
  for the profile that is active on the daemon.
- The avatar images are fetched again at each start (no disk cache), from the daemon on the same
  machine; an image that cannot be loaded shows the initial.
- Not checked by hand with NVDA or Orca yet, nor on a TV.

## Extensions

Notes written in `lib/extensions_section.dart`, `lib/downloads.dart` and `lib/extension_permissions.dart`
(`shortcut:`), details in [extensions.md](extensions.md#known-limits):

- Removing, starting, stopping and replacing an extension are not on the screen yet.
- An extension is installed from the Downloads folder only; on Windows, one moved to another place is
  not followed.
- A setting is sent alone, and a value refused in a field is replaced by the value the daemon kept.
- No extension reaches the devices of the house over IPv4; a private IPv6 address is not denied.

## App shell

Notes written in `lib/app_shell.dart` (`shortcut:`):

- The grid shows as many columns as fit: 7 on a 16:9 screen, more on a wider one, where the canvas
  is wider than 1920 ([default-theme.md](default-theme.md#scale)).

Limits found by reading the code:

- The icons are Material icons standing in for the icon set of the specification.
- The profile in the header is not focusable yet (#303), and Up from the content does not reach the
  header.
- A section left while it was still loading has not had the focus yet, so it stays out of reach of
  the focus while the user is in the menu (that keeps its late autofocus from pulling the focus out
  of the menu): Tab from the menu skips it, and Right or Enter go into it at its first element.
- The `navigation` and `main` roles of the menu and of the content were checked in the semantics
  tree, not yet with NVDA or Orca: whether a screen reader announces the section on arrival is a
  hand check of task #282.
- The key hint bar is not read out: the spoken help (« Aide » key) of the specification is not built.
