# Desktop app: screen reader check (Windows NVDA, Linux Orca)

Part of the [desktop app documentation](README.md).

Question (S0 prototype, issue #9): does a screen reader announce the focus in a list of movies in the
Flutter desktop app?

Answer on Windows: yes, with NVDA. The focused movie, the library buttons and the player buttons are
announced by name as the focus moves, once two defects found by this check were fixed (below).

**Solution chosen for Windows: NVDA.** It is free and open source, so every member and the jury can
run it, it is one of the two most used screen readers, and it reads the app through UI Automation,
the Windows accessibility API used by Flutter. No speech synthesis is built into the app for Windows.
**Solution chosen for Linux: Orca** (see [Linux check](#linux-check-orca)). It announces the focused
movie. The built-in speech synthesis (issue #13) is kept as an option for a person with no screen
reader, off by default (see [Linux fallback](#linux-fallback-built-in-speech-synthesis)).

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
are. No speech synthesis is built into the app for Linux.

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

## Linux fallback: built-in speech synthesis

`flutter run -d linux --dart-define=SPEECH=true` reads the title of each library item that gets the
focus, through speech-dispatcher (`spd-say`, voice espeak-ng; `speech.dart`). It is a prototype of
the fallback plan of ADR 0001: the app speaks by itself, with no screen reader.

- Do not run it together with Orca, both would speak. Without the define, the app is silent.
- Only the library list is spoken, not the buttons, the dialogs or the player.
- Needs the `speech-dispatcher` and `espeak-ng` packages on the system; with no `spd-say`, the app
  stays silent and logs it.
- Covered by a widget test (a fake `speak` receives the title on each focus change).

## Limits

- **Start NVDA before the app.** With the app started first, moving the focus to a button was not
  announced, although NVDA read the button when asked (NVDA+Tab). Restarting the app fixed it. The
  cause, probably in the Flutter Windows embedder, was not investigated.
- On a laptop without an Insert key, Caps Lock can be set as the NVDA key (NVDA settings, Keyboard).
- Not checked: the rating in the labels (needs a TMDB token), the Revoke button of the paired phones
  dialog (its device name is also only in a tooltip), NVDA browse mode, other screen readers
  (Narrator, JAWS).
