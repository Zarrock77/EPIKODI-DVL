# Desktop app: screen reader check (Windows NVDA, Linux Orca)

Part of the [desktop app documentation](README.md).

Question (S0 prototype, issue #9): does a screen reader announce the focus in a list of movies in the
Flutter desktop app?

Answer on Windows: yes, with NVDA. The focused movie, the library buttons and the player buttons are
announced by name as the focus moves, once two defects found by this check were fixed (below).

**Solution chosen for Windows: NVDA.** It is free and open source, so every member and the jury can
run it, it is one of the two most used screen readers, and it reads the app through UI Automation,
the Windows accessibility API used by Flutter.
**Solution chosen for Linux: Orca** (see [Linux check](#linux-check-orca)). It announces the focused
movie. The built-in speech synthesis (issue #13, made a setting by #398) is kept for a person with no
screen reader, on both systems and off by default (see
[Built-in speech synthesis](#built-in-speech-synthesis)).

## Setup

- Windows 10 Home 22H2, NVDA 2026.3 (2026.3.0.58174), Flutter 3.47.8 stable, debug build.
- The demo library (`daemon/scripts/demo_webdav.py`): 20 films and 3 episodes, empty files, no TMDB
  token (so no rating in the labels).
- NVDA is started **before** the app (see [Limits](#limits)).

## Protocol and results (2026-10-26)

| # | Action | Result |
|---|---|---|
| 1 | Open the app, no key pressed | The first movie is announced (it has the focus at start) |
| 2 | Arrow down, 3 times | Each title is announced, as a button |
| 3 | Arrow down to the 20th movie | The last movie is announced; the list scrolls to keep it visible |
| 4 | Arrow up | The previous movie is announced |
| 5 | Shift+Tab or arrow up from the first movie to "Pair a phone" | The button is announced by name |
| 6 | Enter on a movie, then Tab in the player | "Back to the library" is announced at opening, then "Play"; the title is a header |

Step 5 is reached with Shift+Tab or arrow up: the library buttons sit above the list, so Tab from a
movie goes to the next movie.

## Defects found and fixed

- **The focus of a movie was not exposed** (#10). The tile used `excludeSemantics`, which also removed
  the focused state of its `InkWell`, so no node was flagged as focused. The tile now sets `focusable`
  and `focused` itself.
- **The player buttons were silent, NVDA read the movie title instead** (#12). Their name was only
  their tooltip, and NVDA on Windows does not read a tooltip as the name of a button. Each icon now
  has the same text as its `semanticLabel`.

Both are covered by widget tests (`player_overlay_test.dart`, and for the focused state the posters
that replaced the tiles, in `library_section_test.dart`). The rules that
follow from them are in [accessibility.md](accessibility.md).

## Daemon restart notice (2026-11-24, #265)

- Windows 11 Pro, NVDA 2026.3.1, debug build (`WINDOWED=true`, `DAEMON_URL` on port 8765), default
  `uv run` command. NVDA was started first, with `--log-level=12` so that its speech is written to
  its log.
- Protocol: open the app (connect form focused), kill the daemon's `python.exe` with
  `taskkill /F`, read the NVDA log.
- Result: the new daemon started about a second after the kill, and NVDA said « The daemon stopped
  and was started again. The screen was reloaded. », as an alert (the `SnackBar`), then said it a
  second time once the focus was back in the reloaded form (the `sendAnnouncement`). The notice
  also shows a `restart_alt` icon, so it does not rely on colour.
- Not checked: the error screen after failed restarts, with NVDA.

## Linux check (Orca)

Setup: Omarchy (Arch Linux) with Hyprland (Wayland), Orca 51.1, AT-SPI 2.62.1, Flutter 3.47.8
stable, debug build (`flutter run -d linux`), same demo library as above.

Result (2026-10-26): Orca announces the title of the focused movie as the arrow keys move the focus
in the list. The accessibility tree of the app, read over AT-SPI, shows the fields and buttons with
their name and the `focusable` and `focused` states, so the fixes made for NVDA (#10) apply as they
are.

Checked by ear: the movie titles in the list. Checked in the speech log of Orca (`orca --debug-file`):
Tab in the player reads "Pause button". Not checked on Linux: the 20th movie, the paired phones
dialog, other desktops (GNOME, KDE) and X11.

Defect found and fixed: **the pairing code was not read.** The dialog puts the focus on Close, the
code is plain text and a live region is not read by Orca, so only "Close button" was spoken. The
dialog now announces "Pairing code: 1 2 3 4 5 1" when the code appears (`pairing_dialog.dart`, covered
by a widget test).

Not defects: Orca does not announce what the mouse pointer hovers (that is its flat review mode, not
the focus), so the Pause button is announced with Tab, not by hovering. Orca says "grayed" after the
movie title when a tile is selected; the cause was not investigated.

## Built-in speech synthesis

For a person with no screen reader, the app can speak by itself (the fallback of ADR 0001). It is
the « Speech » switch of Settings, « Accessibility » ([settings.md](settings.md#built-in-speech-setting)),
off by default, and saved for the device, not for a profile: it must speak on « Who is watching? »
and on the startup error screen, before a profile is chosen and before the daemon answers.

How it works (`lib/speech.dart`):

- `BuiltInSpeech` listens to the focus of the whole app, once, in `SalonApp`: no screen has speech
  code of its own. While the switch is on, it keeps the semantics tree built (as a screen reader
  does) and, at each focus change, reads the node flagged as focused: its label, value, role, state
  and hint (« Speech, switch, on, Reads aloud… », « Spring, 2 of 120, button », « Home, link,
  selected »). The labels are the ones the screen reader gets ([accessibility.md](accessibility.md)).
- When the focus enters a new page, dialog or section of the app shell, it first says its name: the
  node that names the route, or its heading of level 1 (« Home. Big Buck Bunny, 2008, movie, 1 of
  3, button »; « Camille, profile menu. Switch profile, button »), as ui-spec 10 asks.
- The announcements (`announce` in `speech.dart`, used everywhere instead of
  `SemanticsService.sendAnnouncement`) go to the screen reader and to the speech. What happens in two
  frames in a row is read in one sentence, announcements first, so the button that gets the focus
  after an error does not cut the error (« The daemon did not answer within 30 s. The daemon is not
  available. Retry, button »). A title just announced by its screen is not read twice.
- Each new sentence cuts the one being read, as the focus moved on.
- The voice: `spd-say` (speech-dispatcher) on Linux; on Windows the system voice (SAPI,
  `System.Speech`) through one PowerShell process started with the first sentence and kept for the
  life of the app, one line per sentence. No package is added. Checked on Windows 10 that the script
  runs and that the voices are installed (Hortense, Zira, David); not yet heard through the whole
  app, which is the check of #399.
- The switch's description says not to use it with a screen reader: both would speak.

Tests: `test/speech_test.dart` (what is said for each role and state, the startup error with its
button, a volume from the phone, nothing with the switch off), `test/settings_page_test.dart` (the
switch) and, in the test of each screen, the sentences heard on that screen with a fake voice.

## Limits

- **Start NVDA before the app.** With the app started first, moving the focus to a button was not
  announced, although NVDA read the button when asked (NVDA+Tab). Restarting the app fixed it. The
  cause, probably in the Flutter Windows embedder, was not investigated.
- On a laptop without an Insert key, Caps Lock can be set as the NVDA key (NVDA settings, Keyboard).
- Not checked: the rating in the labels (needs a TMDB token), the Revoke button of the paired phones
  dialog (its device name is also only in a tooltip), NVDA browse mode, other screen readers
  (Narrator, JAWS).
