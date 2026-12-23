# Desktop app (`apps/desktop`)

## Purpose

The desktop app is the living-room screen of the media center. In this POC it does twelve things:

- it starts full screen, and every screen is driven with the arrows, Enter and Back (no mouse);
- it opens on « Who is watching? »: the profile chosen becomes the active one on the daemon, and
  profiles are added, renamed, given an avatar and deleted there ([profiles.md](profiles.md));
- then on the app shell: a menu of the sections, a header with the clock and the active profile,
  and the open section ([app-shell.md](app-shell.md));
- its home screen shows what the active profile can continue watching, resumed where it stopped or
  started over ([resume-choice.md](resume-choice.md)), what entered the library last, the cards of
  the extensions, and a row per section that opens it ([home-screen.md](home-screen.md));
- it shows the movies and the series of the daemon's catalogue as poster grids, loaded page by page
  ([library-and-player.md](library-and-player.md)), the page of a movie with its details and « Play »
  or « Resume » ([detail-pages.md](detail-pages.md)), and a series by season and episode
  ([series-page.md](series-page.md)), each item marked « Started » or « Watched » for the active
  profile ([watch-marks.md](watch-marks.md));
- its Settings screen pairs and revokes phones, opens the sources, and switches the theme at once,
  saved per profile ([settings.md](settings.md), [themes.md](themes.md));
- it lists the installed extensions with their state, installs one from its file once the user has
  accepted its permissions, and changes the settings of one with the keyboard
  ([extensions.md](extensions.md));
- it adds a local folder (picked with the arrows) or a WebDAV share as a source, and removes one
  ([sources.md](sources.md));
- it plays a media item full screen with `media_kit` (libmpv): MP4, MKV and WebM checked, controls
  driven by the keyboard that hide while the video plays, the choice of the subtitles (inside the
  media or files next to it) and of the audio track (audio description marked), and a clear message when a media cannot be played ([playback.md](playback.md),
  [player-overlay.md](player-overlay.md), [track-panel.md](track-panel.md));
- it registers on the daemon as **the player**: a play command sent to the daemon opens the player
  here, and what plays, its position, its pauses, its stop and the volume are reported back
  ([player-channel.md](player-channel.md));
- it starts the daemon itself when none answers, restarts it after a crash, and stops it on exit if
  it started it;
- it authenticates to the daemon with a local token, shows a pairing code for a phone (with the
  daemon address) and lists / revokes the paired phones, in Settings
  ([settings.md](settings.md), `docs/adr/0004-pairing-and-authentication.md`);
- it plays media through the daemon streaming route, never straight from the WebDAV share (ADR 0002).

It is a client of the daemon: it keeps no library or profile data of its own. The daemon remains the single
authority over the library (see `docs/adr/0002-daemon-clients-architecture.md`).

## Files

| File | Role |
|---|---|
| `lib/main.dart` | Entry point: opens the player channel and the events of the daemon, builds `SalonApp` (which starts the daemon behind `DaemonGate` and opens the player on a play command) |
| `lib/daemon_gate.dart` | `DaemonGate`: the startup screen while the daemon starts, the error screen (Retry, Quit) when it cannot, the notice and reload after a restart |
| `lib/daemon_client.dart` | Daemon client interface, implementation on the generated API client, data models |
| `lib/app_shell.dart` | `AppShell`: the menu, the header, the open section and the key hint bar; `ShellSection` |
| `lib/home_section.dart` | `HomeSection`: the home screen, its rows, how they are read, and the arrows between them |
| `lib/widget_band.dart` | `WidgetBand`: the cards of the extensions on Home, their blocks, what fits, their focus and spoken text; `widgetIcon`, `widgetSpoken` (see [home-screen.md](home-screen.md#the-widget-slot)) |
| `lib/poster_row.dart` | `PosterRow`: a row of posters with its title, count and the entry to its section (`RowLink`), or its loading, empty or error state (`RowContent`) |
| `lib/library_section.dart` | `LibrarySection`: the Movies or Series section, its loading, indexing, empty and error states; `SourcesChanged` |
| `lib/poster_grid.dart` | `PosterGrid`: the poster grid, its pages and its keys; the posters (`Poster`, `PosterCell`), also used by the rows |
| `lib/detail_page.dart` | `MoviePage`, and what the detail pages share: `DetailFrame` (backdrop, veils, scrolling), `DetailHeader` (poster, title, facts, state, actions, synopsis, cast), `Attribution`, `Waiting` |
| `lib/series_page.dart` | `SeriesPage`: a series, its seasons and the episodes of the chosen one |
| `lib/resume_dialog.dart` | `chooseStart` and `ResumeDialog`: « Resume » or « Start over » for an item with a resume point, started from a poster or a row |
| `lib/watch_marks.dart` | `WatchBadge` and `WatchBar` (the « Started » and « Watched » marks), `WatchState`, the spoken state and the written durations |
| `lib/canvas.dart` | `TvCanvas`: lays the app out on the 1920 × 1080 canvas and scales it to the screen (see [default-theme.md](default-theme.md#scale)) |
| `lib/theme.dart` | `DvlTheme` with its colour roles, text styles, focus ring and motion; the theme files and the theme shown (see [themes.md](themes.md), [default-theme.md](default-theme.md)) |
| `lib/components.dart` | Parts shared by the screens: `ScreenTitle`, `Eyebrow` (a section title), `DvlButton` (ui-spec 6.2, standard or `compact`), `ErrorAlert`, `DvlChip`, the value picker (`ValuePicker`, `PickerChoices`, `adjustShortcuts`), `showDvlDialog` and `LoadingSign`, which follow « Reduce animations » |
| `lib/subtitle_loader.dart` | `SubtitleLoader`: applies a choice of subtitles to libmpv and knows which files it loaded or could not load, apart from the page and libmpv so it is tested |
| `lib/subtitle_style.dart` | `SubtitleStyle` (size, colour, background, delay) and its choices, `SubtitleStyleSelection` (the style of the active profile), `SubtitleBox` (the subtitles as drawn), the delay in words |
| `lib/profiles_page.dart` | `ProfileGate` (« Who is watching? », then the app shell) and `ProfilesPage`, with its manage mode and « Quit DVL? » (see [profiles.md](profiles.md)) |
| `lib/profile_code.dart` | `CodeField` (one box per digit) and `ProfileCodePage`, the code asked to leave a child profile; `withProfileCode` sends a request that may need it |
| `lib/profile_form.dart` | `ProfileFormPage`: name, avatar picker, child profile (maximum rating, code), save, delete after a confirmation |
| `lib/setting_row.dart` | `SettingRow` and `SettingSwitch` (ui-spec 6.8: a link, a switch or a value picker), `StatusLine`, `SettingSaves` (the saves of one setting, in order): the rows of the settings, of the profile form and of the extension pages |
| `lib/profile_avatar.dart` | `ProfileAvatar`: the SVG image of the daemon, or the initial of the name |
| `lib/sources_page.dart` | Sources page, the add steps, the folder picker, the network share form (see [sources.md](sources.md)) |
| `lib/focus_navigation.dart` | `FocusNavigation`: the keys shared by every screen (Back, arrows out of text fields and sliders, a held Enter or Back that acts once), `BackIntent`, `BackAction` |
| `lib/focus_style.dart` | The focus look, drawn with the theme's ring: `FocusRing` (the ring of the specification), `FocusableCard` (outline and growth) and `buttonFocus` (the Material buttons) |
| `lib/player_page.dart` | Full-screen player, the `PlayerOverlay` widget and `AutoHideOverlay` which hides it, `PlayerSubtitles` (the subtitles above the controls), the `PlaybackErrorView` shown when a media cannot be played, and the volume kept between videos (`PlayerVolume`, `PlayerVolumeScope`) |
| `lib/track_panel.dart` | `TrackPanel` and `showTrackPanel`: « Subtitles and audio » over the player; `SubtitleTracks`, `SubtitleChoice`, `AudioTracks`, and the words of a track (language names, channels, audio description, subtitle files) |
| `lib/playback_monitor.dart` | `PlaybackMonitor`: what `PlayerPage` does with libmpv's reports (the playback reports to the link, a media that cannot be opened), apart from the page and libmpv so it is tested |
| `lib/playback_failure.dart` | `cannotOpen` (whether a libmpv error means the media cannot be opened), `PlaybackFailure` (why: message and code) and `diagnosePlaybackFailure`, which finds the cause |
| `lib/pairing_dialog.dart` | `PairingDialog`: asks `POST /pairing` and shows the code with its countdown, its QR code and the daemon address |
| `lib/speech.dart` | `BuiltInSpeech`: the built-in speech synthesis that reads the focus and the announcements on every screen; `announce`; the voices of Linux and Windows (see [screen-reader-check.md](screen-reader-check.md#built-in-speech-synthesis)) |
| `lib/device_settings.dart` | `DeviceSettings`: the settings of this device (the speech, « Reduce animations »), in a file of the user's configuration folder, `DeviceSettingsScope`, and `ReduceAnimations` that applies the second one to the app |
| `lib/settings_page.dart` | `SettingsPage`: the settings screen (tab list and panel); « Accessibility » turns the built-in speech and « Reduce animations » on or off; « Subtitles » sets the subtitle style of the profile; « Display and themes » its theme; « Devices and remote » pairs a phone, lists `GET /devices` and revokes a phone (`DELETE /devices/{id}`) after a confirmation; « Sources » opens the sources page |
| `lib/extensions_section.dart` | `ExtensionsSection`: the installed extensions; `ExtensionPage`: the page of one, its settings changed with the keyboard (see [extensions.md](extensions.md)) |
| `lib/install_page.dart` | `InstallPage`: the extension packages of the Downloads folder; `InstallDialog`: what one will be able to do, before it is installed |
| `lib/extension_permissions.dart` | The sentence of each extension permission |
| `lib/downloads.dart` | The Downloads folder of the user and its extension packages |
| `lib/daemon_channel.dart` | `DaemonChannel`: a WebSocket of the daemon, connected with the token and connected again when it is lost |
| `lib/event_link.dart` | `EventLink`: the `/ws/events` connection, which says what to read again (`DaemonChange`) (see [daemon-connection.md](daemon-connection.md#what-changes-on-the-daemon-libevent_linkdart)) |
| `lib/stopped_extensions.dart` | `StoppedExtensions`: the messages about the extensions stopped after a failure, shown by the app shell (see [extensions.md](extensions.md#a-stopped-extension)) |
| `lib/player_link.dart` | `PlayerLink`: the `/ws/player` connection (play, pause and resume commands in, playback and volume reports out), `PlayCommand`, `NowPlaying`, `PlaybackSession`, `StopReason` |
| `lib/daemon_launcher.dart` | `DaemonLauncher`: starts the daemon when it is not running, restarts it after a crash, stops it on exit |
| `tool/seek_bench.dart` | Seek benchmark over the daemon stream route, run by hand (see [seek-measurements.md](seek-measurements.md)) |
| `tool/playback_bench.dart` | 4K full-screen playback under `PlayerOverlay`, prints the rendering path and the decoder, run by hand (see [playback-measurements.md](playback-measurements.md)) |
| `tool/grid_bench.dart` | The Movies grid with 1000 movies in memory and their posters served on this machine, a key held through it and back, prints the frame times and the memory, run by hand (see [grid-measurements.md](grid-measurements.md)) |
| `tool/format_check.dart` | Plays files through the daemon stream route (start, seeks, pause, end) and prints a table, run by hand (see [format-checks.md](format-checks.md)) |
| `test/app_shell_test.dart` | Widget tests of the app shell: menu keys, sections, focus memory, semantics, key hints, clock |
| `test/semantics_check.dart` | `expectReadableFocus`: the check of the semantics tree that the test of every screen runs (see [accessibility.md](accessibility.md#checked-by-the-tests)) |
| `test/fake_client.dart` | The fake daemon client of the widget tests (library, profiles, phones, extensions and their cards), the TV canvas, `pumpApp`, a fake player link |
| `test/home_widgets_test.dart` | The cards of the extensions on Home: place, blocks, keys, a button, out of date, a refresh, 150 % text |
| `test/home_section_test.dart` | Widget tests of the home screen: rows, states, keys, labels, Enter, reading again (profile, index, player) |
| `test/fake_images.dart` | The poster images of the widget tests (`FakeImages`): served, missing or held, with no request outside |
| `test/library_section_test.dart` | Widget tests of the Movies and Series sections and of the poster grid |
| `test/poster_grid_test.dart` | Widget tests of the poster grid alone: answers after a new read, the focus, the failed page, the states of a poster and the contrast of their marks |
| `test/poster_image_test.dart` | The image of a poster: the token, the size decoded, the gradient while it loads, without one or when it fails, the contrast of the title over a white one |
| `test/detail_page_test.dart` | Widget tests of the movie page: with and without metadata, each state, back from the player, 150 % text, errors, speech |
| `test/series_page_test.dart` | Widget tests of the series page, its episodes and their states |
| `test/resume_dialog_test.dart` | Widget tests of the resume dialog: when it asks, each button, Cancel and Back, names, speech, 150 % text |
| `test/salon_app_test.dart` | Widget tests of `SalonApp`: play commands, the volume report, the token of a play command |
| `test/profiles_page_test.dart` | « Who is watching? » with the same fake client |
| `test/profile_code_test.dart` | The code of a child profile: right, wrong, too many attempts, Back, the arrows alone, what is read out |
| `test/profile_form_test.dart` | The profile form: create, change, delete, and their refusals |
| `test/child_profile_form_test.dart` | A child profile: create, change, delete, its codes, each refusal, the card and the role, the Series grid after a switch |
| `test/sources_page_test.dart` | Widget tests of the sources page and the folder picker |
| `test/player_overlay_test.dart` | Widget tests of the overlay (controls, keys, focus, announcements) and of `PlayerVolume` |
| `test/auto_hide_overlay_test.dart` | Widget tests of the automatic hiding of the overlay, on the fake clock of the tests |
| `test/track_panel_test.dart` | The track panel with fake tracks and subtitle files: words, order, check, focus, choices, announcements, audio description, subtitle delay, Back |
| `test/subtitle_loader_test.dart` | `SubtitleLoader` with a fake libmpv: a file loaded once, a failed one, a file chosen twice, a closed player |
| `test/subtitle_style_test.dart` | `SubtitleStyle`: the daemon values read as the choices of the screen, the delays and their words, the contrast of each colour on both boxes |
| `test/playback_error_view_test.dart` | Widget tests of the playback error view (message, focus, announcement, contrast) |
| `test/playback_failure_test.dart` | `diagnosePlaybackFailure` against a real HTTP server on the loopback interface and temporary files |
| `test/playback_monitor_test.dart` | `PlaybackMonitor` with a player state set by the test, a fake diagnosis and a real WebSocket server on the loopback interface |
| `test/focus_navigation_test.dart` | Widget tests of the keyboard navigation and of the focus look |
| `test/daemon_client_test.dart` | `HttpDaemonClient` with a fake Dio adapter: token header, pairing code, 401, catalogue pages, stream URL, devices, extensions, their packages, their settings and their cards |
| `test/pairing_dialog_test.dart` | The pairing dialog with a fake client: code, countdown, QR code, loopback sentence |
| `test/settings_page_test.dart` | The settings screen with a fake client: the Speech and « Reduce animations » switches, list, empty list, confirmation, refusals, the keyboard path from Home, the Sources tab, contrast |
| `test/extensions_section_test.dart` | The Extensions section and the page of an extension with a fake client: states, the loading with « Reduce animations », each kind of setting, a refusal, the focus, labels, 150 % text |
| `test/install_page_test.dart` | The sentences of the permissions, the Downloads folder, and the installation of an extension with a fake client: accept, Cancel, Back, each refusal, long sentences |
| `test/speech_test.dart` | The built-in speech: what it says for each role and state, an error with its button, a volume from the phone, silence when it is off |
| `test/reduce_animations_test.dart` | « Reduce animations » over the whole app: nothing moves after a key, the page fade without it, the loading sign, the speech |
| `test/device_settings_test.dart` | `DeviceSettings`: defaults, saving and reading again, the other setting kept, an unreadable file, the path of the file |
| `test/player_link_test.dart` | `PlayerLink` against a real WebSocket server on the loopback interface |
| `test/event_link_test.dart` | `EventLink` against the same server: the token, what each event says to read, a gap, another connection |
| `test/stopped_extensions_test.dart` | The messages about the stopped extensions: once each, a film, the keys, the speech; what is read again when the daemon says so |
| `test/daemon_launcher_test.dart` | `DaemonLauncher` with a fake process starter and a mocked `/health` |
| `test/theme_test.dart` | The theme files, their contrast, the loader and its refusals, the text styles, the focus ring given to the buttons |
| `test/canvas_test.dart` | `TvCanvas` at 1080p, 720p, 4K, in a square window and in a minimised one |
| `test/daemon_gate_test.dart` | The startup and error screens with a fake launcher: one message per case, Retry, Quit, contrast, the restart notice |

Platform folders (`windows/`, `linux/`) are the standard Flutter runners and are not described here.

## How it works

1. `main()` initializes the Flutter binding and `media_kit`, starts `PlayerLink`, registers an exit
   hook (`AppLifecycleListener.onExitRequested`: close the link and stop the daemon if the launcher
   started it, 5 s at most) and starts `SalonApp` at once with an `HttpDaemonClient` and the link.
   `DaemonGate` shows a startup screen while `DaemonLauncher` makes sure a daemon answers, then
   « Who is watching? » ([profiles.md](profiles.md)) and, once a profile is chosen, the library; when
   the daemon cannot start, a full-screen error says why, with Retry and Quit (see
   [daemon-connection.md](daemon-connection.md)). The window turns full screen after the first frame
   ([keyboard-navigation.md](keyboard-navigation.md)).
2. `SalonApp` opens `AppShell` on Home, with the focus on its menu entry ([app-shell.md](app-shell.md)).
   A section is built when it is opened for the first time.
3. Movies and Series are a `LibrarySection` each: it reads the first page of `GET /movies` or
   `GET /series`, then shows the poster grid, or a loading, indexing, empty or error state
   ([library-and-player.md](library-and-player.md)). The grid loads the next pages as the user
   moves.
4. Enter (or a click) on a movie pushes its `MoviePage`, whose « Play » or « Resume » pushes
   `PlayerPage` with its stream URL, the Bearer header (`authHeaders`), its library media id and the
   start position. Enter on a series pushes its `SeriesPage`, where Enter on an episode plays it the
   same way; « Continue watching » on Home plays too. An item with a resume point asks first
   « Resume » or « Start over » ([resume-choice.md](resume-choice.md)). When the player closes, the
   pages and sections below it read the progress again.
5. `PlayerPage` opens that URL in a `Player` (`Media(url, httpHeaders:)`) and draws the video with `NoVideoControls`, so the
   only controls are the overlay. Position, duration and playing state come from the player
   streams and are passed to `PlayerOverlay`, which `AutoHideOverlay` hides while the video plays.
   A media that cannot be opened shows `PlaybackErrorView` instead, and a media that ends goes back
   to the screen it was started from ([playback.md](playback.md)).
6. When the daemon sends a `play` command, `SalonApp` goes back to the app shell (`popUntil` first
   route) and pushes a `PlayerPage` for it, so a new command replaces the video that is playing.
   `PlayerPage` reports to the link, through its `PlaybackMonitor`, when the media starts, on every
   change of the player streams and when it stops; the link sends `position` about once per second, the pauses and the stop at
   once, and the whole state again after a reconnection (see [player-channel.md](player-channel.md)).

## Pages

| Page | What is in it |
|---|---|
| [app-shell.md](app-shell.md) | The frame of every screen: menu, header, sections, keys, focus memory, key hint bar |
| [home-screen.md](home-screen.md) | The home screen: its seven rows, their states, keys and labels, and the cards of the extensions |
| [daemon-connection.md](daemon-connection.md) | The HTTP client and how the app starts and stops its daemon |
| [profiles.md](profiles.md) | « Who is watching? », the manage mode, the profile form and the avatars |
| [library-and-player.md](library-and-player.md) | The Movies and Series sections: states, the poster grid, its keys and labels, playing a movie |
| [detail-pages.md](detail-pages.md) | The page of a movie, and the frame and header it shares with a series: backdrop, details, Play or Resume, states, labels |
| [resume-choice.md](resume-choice.md) | « Resume » or « Start over »: where it is offered, the resume dialog, keys, labels |
| [series-page.md](series-page.md) | The page of a series: its seasons, the episodes of the chosen one, keys, states, labels |
| [watch-marks.md](watch-marks.md) | The « Started » and « Watched » marks: rules, where they show, spoken labels, contrast |
| [playback.md](playback.md) | How a media is played: from the library or a command, through the stream route, formats, the end, the errors |
| [player-overlay.md](player-overlay.md) | The controls over the video: layout, seek bar, volume, automatic hiding |
| [track-panel.md](track-panel.md) | « Subtitles and audio »: opening it, the subtitles (tracks of the media and files of the daemon), the audio tracks, audio description, the subtitle delay of a video, accessibility |
| [player-channel.md](player-channel.md) | The desktop side of `/ws/player`: connection, commands, playback reports |
| [sources.md](sources.md) | The sources page: adding a local folder or a share, the folder picker, removing a source |
| [pairing.md](pairing.md) | The pairing dialog: code, countdown, QR code |
| [settings.md](settings.md) | The settings screen: « Accessibility » (speech, « Reduce animations »), « Devices and remote » (pair, list and revoke phones), « Sources », « Subtitles » (size, colour, background, delay per profile), « Display and themes » |
| [themes.md](themes.md) | The themes: `DvlTheme`, the `ThemeData` mapping, the loader, the theme of each profile, the contrast check |
| [default-theme.md](default-theme.md) | The look of the TV: the bundled fonts, the text styles, the scale of the interface, the text size, the colour roles, the focus ring, the motion and the logo |
| [keyboard-navigation.md](keyboard-navigation.md) | Keys, the shared focus manager, the focus look, full screen |
| [accessibility.md](accessibility.md) | What is implemented, rules for new widgets |
| [configuration.md](configuration.md) | Defines and environment variables |
| [run-and-test.md](run-and-test.md) | How to run the app and how to test it |
| [grid-measurements.md](grid-measurements.md) | A key held through a grid of 1000 movies: frame times and memory, the two defects found and fixed |
| [seek-measurements.md](seek-measurements.md) | Seek benchmark of `media_kit` over the daemon stream route: method, numbers, how to reproduce |
| [playback-measurements.md](playback-measurements.md) | 4K full-screen playback with the overlay: hardware decoding, CPU and RAM, the Linux rendering fix |
| [format-checks.md](format-checks.md) | MP4, MKV and WebM through the stream route: start, seeks, pause, end, per file and OS; the defect it found |
| [screen-reader-check.md](screen-reader-check.md) | NVDA check on Windows and Orca check on Linux (S0 prototype): protocol, results, defects fixed, solution chosen |
| [tv-check.md](tv-check.md) | The default theme seen on a TV from 3 m: protocol and results (to do) |
| [known-limits.md](known-limits.md) | Shortcuts and what is not verified |
