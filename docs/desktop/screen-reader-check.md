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
- While a dialog or a page closes, what is under it is hidden from the semantics until the end of the
  animation: the speech waits for the element that has the focus (500 ms at most), then reads it.
- `announcerOf(context)` is `announce` for a result that may come once its panel is closed (a
  subtitle file loaded after Back).
- A hidden password is read « password field », without its bullets.
- Each new sentence cuts the one being read, as the focus moved on.
- The voice: `spd-say` (speech-dispatcher) on Linux; on Windows the system voice (SAPI,
  `System.Speech`) through one PowerShell process started with the first sentence and kept for the
  life of the app, one line per sentence. No package is added. The script reads its input through an
  asynchronous stream, because Dart opens it as an overlapped pipe: read with `[Console]::In`, the
  voice said one sentence, then nothing, and stayed alive after the app (found by ear on 2026-12-08,
  #399).
- The language: the app is in English, so both voices ask for English (`--language en` for
  `spd-say`, `SelectVoiceByHints` with `en-US` for `System.Speech`) and keep the default voice of
  the system when no English one is installed (#446). This is the « Automatic » voice.
- The voice, the speed and the volume (#450) are device settings
  ([settings.md](settings.md#built-in-speech-setting)), read at each sentence (`VoiceOptions`), so a
  change applies to the next one without a restart. `SystemVoice` is the voice of the system:
  `WindowsVoice` or `SpeechDispatcherVoice`, each with the list of the English voices installed.
  - Speeds (`SpeechSpeed`): Very slow, Slow, Normal, Fast, Very fast. Each one gives a `Rate` to
    `System.Speech` (-5, -2, 0, 3, 6, on a scale of -10 to 10) and a `--rate` to `spd-say` (-60,
    -30, 0, 30, 60, on -100 to 100). Normal gives no `--rate`: the speed of the system.
  - Volume: 10 % to 100 % by 10, the volume of the voice alone (the films keep theirs); never 0,
    the « Speech » switch makes it silent. `System.Speech` takes the percentage; `spd-say` gets
    `--volume` from -80 (10 %) to 80 (90 %), and none at 100 %.
  - Windows: each line sent to the PowerShell process is a JSON object (text, voice, rate, volume),
    so a voice name is data, never code. A voice that is no longer installed makes `SelectVoice`
    fail: the process takes the automatic voice and goes on. The list comes from
    `GetInstalledVoices()`, English and enabled only, shown by their short name (« Microsoft Zira
    Desktop » is « Zira »). Both scripts write in UTF-8 (`utf8Output`), so a name keeps its accents.
  - Linux: `--synthesis-voice <name>` in place of `--language en` when the voice is in the list of
    `spd-say --list-synthesis-voices` (English ones only), read once; else the automatic choice.
- The switch's description says not to use it with a screen reader: both would speak.

Tests: `test/speech_test.dart` (on Windows, the real voice process, silent, over several sentences,
then with a change of voice and speed between two sentences and a voice that is not installed; the
`spd-say` arguments of each option, its list of voices for two engines, and what is run when the voice
is not in it or when it cannot be read; what is said for each role and state, the startup error with its button, a volume from the phone, a
result after its panel closed, nothing with the switch off), `test/settings_page_test.dart` (the
switch) and, in the test of each screen, the sentences heard on that screen with a fake voice.

## Full walkthrough (#399)

The same flow, with the keyboard only, run three times: NVDA on Windows, the built-in speech with no
screen reader, and Orca on Linux. Results on 2026-12-08, Windows 10 Home 22H2 (19045.6466), debug build:

| Run | Result |
|---|---|
| NVDA 2026.3 (2026.3.0.58174) | Heard as expected, no defect reported |
| Built-in speech, NVDA closed | One defect, fixed: it stopped after its first sentence (see [above](#built-in-speech-synthesis)). Run again after the fix: heard as expected |
| Orca | **Not run yet**: it needs a Linux machine |

Checked by ear: the NVDA log was at its normal level, so it holds no sentence to quote. Not confirmed: a
real phone paired until the end of step 7 (no phone was paired in the database afterwards), so the
« Revoke » row is only covered by the widget tests.

Before starting:

- a build of the app, and a demo library with **real** files
  (`daemon/scripts/install_demo_library.py --reduced`, then `daemon/scripts/demo_webdav.py`): an empty
  file cannot be played;
- a film with an external subtitle file, for step 4;
- a phone with the mobile app on the same Wi-Fi, for step 7;
- NVDA or Orca started before the app, « Speech » off; for NVDA, the speech log
  (`--log-level=12`), for Orca `--debug-file`;
- for the built-in speech, the screen reader closed and « Speech » on.

The expected sentences are the ones the built-in speech says, taken from the app in a test with fake
data: the titles, the counts and the addresses change with the library. NVDA and Orca must give the
same name, role, state and position, in their own words and order.

| Step | Keys | Expected |
|---|---|---|
| 1. First launch | Open the app | « Who is watching? Camille, profile, 1 of 2, button » |
| | Right | « Sam, profile, 2 of 2, button » |
| 2. Home and Movies | Enter on a profile | « Home. Big Buck Bunny, 2008, movie, 1 of 3, button » |
| | Right | « Spring, movie, 2 of 3, button » |
| | Back | « Home, link, selected » |
| | Down, then Enter | « Movies, link », then « Movies. Big Buck Bunny, 2008, 1 of 2, button » |
| | Right | « Spring, 2 of 2, button » |
| 3. A film, then play | Enter on the film | « Spring. Play, button » |
| | Enter on Play | The title of the film, then « Pause, button » |
| | Right | « Forward 10 seconds, button » |
| | Up, then Right | « Position, 1:05 of 1:30:00, slider », then « Forward 10 seconds, 1:15 » |
| 4. Subtitles and audio | Menu | « Subtitles and audio. Off, 1 of 3, button, selected » |
| | Down, then Enter | « French, 2 of 3, button », then « Subtitles: French » |
| | Right | « French, Commentary, 5.1, 2 of 2, button » (an audio track) |
| | Down, then Right | « Subtitle delay, For this video, No delay, slider… », then « Subtitle delay: 0.1 seconds later » |
| | Back | The title of the film, then the control that had the focus |
| | Back | « Player controls hidden. Press any key to show them. » |
| | Back | « Spring. Play, button » |
| 5. Settings | Settings in the menu, Enter | « Settings. Speech, switch, off, Reads aloud the element that gets the focus… » (« on » with the built-in speech) |
| | Enter, twice | With a screen reader, the new state each time and « Setting applied. » (the speech talks over it between the two). With the built-in speech, silence, then « Setting applied. Settings. Speech, switch, on… » |
| | Left, Down, Enter | « Accessibility, button, selected », « Subtitles, button », « Size, 100 %, slider » |
| | Right | « Size: 125 %. Setting applied. » |
| | Back, Down, Enter | « Subtitles, button, selected », « Display and themes, button », « Theme Veillée, 1 of 2, button, selected » |
| | Down, then Enter | « Theme High contrast (Repère), 2 of 2, button », then « Setting applied. » |
| 6. Add a share | Left, Down twice, Enter | « Manage the sources, button, Add or remove a folder or a network share. » |
| | Enter | « Sources. Add a source, button » |
| | Enter | « Add a source. A folder of this computer, button » |
| | Down, then Enter | « A network share (WebDAV), button », then « Add a network share. Address, http://127.0.0.1:8080/media, text field » |
| | Down, then Down | « User name (optional), text field », then « Password (optional), password field » |
| | « Test the connection », Enter | « The connection works: the share answers. It can be added. » |
| | A wrong address, Enter | The reason at once (« Unreachable: the share does not answer… »); the focus is in the address |
| | Back | The page under the form, then its focused button |
| 7. Pair a phone | Settings, « Devices and remote », Enter | « Pair a phone, button, Show a code and a QR code for the phone app. » |
| | Enter | « Pairing code: 1 2 3 4 5 1. Pair a phone. Close, button » |
| | Pair the phone, then Back | « Settings. Pair a phone, button… » |
| | Down | « Revoke <phone>, 1 of 1, button, ID … » |

**Review of the sentences (#452, 2026-12-15).** The expected sentences above were read by the
product owner, and timed with Zira (Windows 10, `System.Speech`, Normal speed) by the length of
their recording: the longest are the Speech switch with its description (12.2 s), the address of a
network share (11.3 s, the value typed), the pairing code (7.4 s, its digits apart on purpose) and a
Home poster (7.3 s). One change was made: « External file » is said after a subtitle file only when
a track inside the media has the same name ([track-panel.md](track-panel.md#subtitles)). The
position (« 1 of 3 ») is kept: it gives the size of a list and tells its end from a key that did
nothing. Not done: listening to the whole walkthrough again by ear, with the built-in speech and with
NVDA, after the change.

Preparing it found three defects, fixed with widget tests: the dialogs were named « Alert » instead of
their title; the title of the player was read with the times and the volume; the built-in speech said
nothing when a dialog or a page closed.

## Limits

- **Start NVDA before the app.** With the app started first, moving the focus to a button was not
  announced, although NVDA read the button when asked (NVDA+Tab). Restarting the app fixed it. The
  cause, probably in the Flutter Windows embedder, was not investigated.
- On a laptop without an Insert key, Caps Lock can be set as the NVDA key (NVDA settings, Keyboard).
- Not checked: the rating in the labels (needs a TMDB token), the Revoke button of the paired phones
  dialog (its device name is also only in a tooltip), NVDA browse mode, other screen readers
  (Narrator, JAWS).
