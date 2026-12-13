# December follow-up: demo script and feedback

The follow-up of the milestone « Follow-up (December) », due on **2026-12-13**. User story #198,
tasks #400 (prepare and rehearse the demo) and #401 (record the feedback and turn it into issues).

This page holds the demo script, the setup checklist, the status to present, the rehearsal record
and the template of the feedback. What was checked on `dev`, and how, is said in each step: nothing
here is described as working without that check. The stories shown depend on what is merged by then:
**the PO decides**, and updates the « State on `dev` » column the day before.

## Status to present (1 minute)

State of `dev` on 2026-12-02: release [0.3.0](https://github.com/Zarrock77/EPIKODI-DVL/blob/dev/CHANGELOG.md)
(Sprint 3) and the mDNS story #74 (pull request #418). Sprint 4 aims at the remote control, themes, extensions and packages.

| Area | Done (merged on `dev`) | Not done yet (open story, Sprint 4) |
|---|---|---|
| Library | WebDAV share and local folder as sources, kept in SQLite; initial and incremental scan; file name recognition (65 hard cases); TMDB enrichment (needs a token); local image cache, browsing offline | Add a network source from the UI flow of the spec (#89), share login stored securely (#91), containerised demo share (#94), audio tags (#98) |
| Playback | `media_kit` full screen, keyboard controls, resume per profile (« Resume » or « Start over »), clear error messages | Audio tracks and subtitles (#122) |
| Profiles | « Who is watching? », add, rename, delete, switch from the header | — |
| Remote control | Pairing with a 6-digit code or a QR code shown on the TV, revocation, real-time events; the mDNS announce carries the API version and a stable daemon id, also given by `GET /health` (#74) | Mobile app foundations (#158), find and pair from the app (#160), relay of the commands (#78) |
| Interface | App shell, home rows, Movies and Series grids, detail pages, keyboard everywhere | Default TV theme (#174), hot-swappable themes (#154), screen reader story (#179) |
| Extensions | ADR 0006 and the Deno and WebAssembly isolation prototypes | Package format (#135), loading in isolation (#137) |
| Delivery | CI on every pull request (only the parts changed), pre-commit hooks, releases 0.1.0 to 0.3.0 | Installable packages on every merge (#54): the releases carry no package yet |

Not in Sprint 4: parental control (#131, planned for v1.0.0).

Tests on 2026-12-02 (this branch, with `dev` at `7e07146`): daemon 515 passed, desktop app 258
passed, mobile app 40 passed.

## Roles

Three roles; the PO writes who takes which one before the rehearsal.

| Role | Who | Does |
|---|---|---|
| **A, presenter at the TV** | to fill | Speaks the status, drives the desktop app with the keyboard, shows the screen reader |
| **B, presenter with the phone** | to fill | Discovery, pairing and the phone command; holds the phone so the jury sees it (or mirrors it) |
| **C, notes and time** | to fill | Watches the clock, says when a step runs late, notes every remark and question in the [feedback template](#feedback-record-template-401) |

## Setup checklist

### The day before

- [ ] Demo PC on Windows 11, `dev` (or the release the PO picks) pulled, `uv sync` in `daemon/`,
      `flutter pub get` in both apps, one full `flutter run -d windows` to compile. On 2026-12-01
      `flutter build windows --release` failed here at its install step, after a cut download of the
      `media_kit` archives (cause not confirmed): demo with `flutter run`.
- [ ] **No installable package exists yet** (#54 open, no asset on the 0.3.0 release). If #54 is
      merged, install its package instead and tick « start from the installed package » in the script.
- [ ] Demo library installed **before** the WebDAV server is started:
      `uv run python scripts/install_demo_library.py --reduced` from `daemon/` (drop `--reduced` for
      the whole library, 2.9 GB). Started earlier, `demo_webdav.py` fills `media-demo/` with empty files
      that list but do not play, and they stay: delete `daemon/media-demo/` and install again. On
      2026-12-01 the download ran at a few MB per minute here: do it on a good network, the day before.
- [ ] `daemon/media-demo/LICENCES.md` exists, and `Coffee Run.mp4` and `Wing It! (2023).mp4` are not
      0 bytes.
- [ ] Phone (Android) with the mobile app installed (`flutter run` or `flutter build apk --debug`
      from `apps/mobile`), on the same Wi-Fi as the PC. Check the Wi-Fi of the room: a guest network
      or client isolation blocks the phone ([getting started, path 3](getting-started.md#path-3-a-real-phone-on-the-same-wi-fi-the-demo-setup)).
- [ ] NVDA installed on the PC ([screen reader check](desktop/screen-reader-check.md)).
- [ ] Plan B recorded: a screen video of the whole script (Win+Alt+R with the Xbox Game Bar), and a
      video of the phone screen, on the PC **and** on a USB key.

### 30 minutes before

- [ ] Terminal 1, from `daemon/`: `uv run python scripts/demo_webdav.py`.
- [ ] Terminal 2, from `apps/desktop/`: `$env:MEDIAD_HOST = "0.0.0.0"`, then `flutter run -d windows`
      (the app starts the daemon, which inherits the variable). Allow `python.exe` on **private
      networks** if Windows asks.
- [ ] Source `http://127.0.0.1:8080/media` added and indexed (Settings, Sources), one profile per
      presenter created, one movie played half way so « Continue watching » has an item.
- [ ] From the phone's browser, `http://<PC address>:8000/health` answers `{"status":"ok"}`.
- [ ] **No secret on screen**: no `TMDB_READ_TOKEN` or `MEDIAD_LOCAL_TOKEN` typed in a visible
      terminal, `.env` closed, terminals minimised or on another screen. Set the TMDB token before the
      jury arrives, or show the library without it (no posters).
- [ ] NVDA started **before** the app (started after, it may not read the app), volume up.
- [ ] Phone charged, notifications off, screen timeout long.

## Demo script (8 minutes, plan B for each step)

« State on `dev` » says what was checked on 2026-12-01 and how. « Not checked » means nobody ran it
end to end for this page: the rehearsal must.

| # | Time | Who | What to show (criterion of the brief) | State on `dev` (2026-12-01; step 6 on 2026-12-02) | Plan B |
|---|---|---|---|---|---|
| 1 | 1:00 | A | Status table above, and the architecture in one sentence: the daemon is the single authority, the TV app is the player, the phone is a remote | Slides or this page | — |
| 2 | 0:30 | A | Start: the app opens on its startup sentence and starts the daemon itself | Daemon started from a terminal and answering `/health`: checked. The app starting it: covered by its tests and by the S0 check ([daemon connection](desktop/daemon-connection.md)), not rerun here. Not from an installed package (#54) | App already started before the jury arrives; say it starts the daemon and show the log line in terminal 2 |
| 3 | 1:00 | A | Profiles: « Who is watching? », choose one, switch from the header chip | Profile routes checked by hand (`GET /profiles`); screens covered by the desktop tests, not clicked here | Video |
| 4 | 1:30 | A | Library from the demo share: Movies and Series grids, a detail page; say the file names are hard on purpose | Source added, indexed (26 files found, 1 to review), 22 movies and 1 series listed by the API, `Range` streaming answers `206`: checked by hand | Add `daemon/media-demo` as a **local folder** source (no network needed); else video |
| 5 | 1:30 | A | Playback and resume: play a real movie (Coffee Run or Wing It!), keyboard controls, stop half way, open it again: « Resume » or « Start over » | Not played here: covered by the tests and the 0.3.0 checks ([resume choice](desktop/resume-choice.md)). Pick an item whose file is not 0 bytes | Video |
| 6 | 1:00 | B | Phone discovery and pairing: the app finds « Media daemon », A opens Settings, Devices and remote, Pair a phone; B types the 6-digit code | mDNS announce seen from the PC (`Media daemon`, LAN address, port 8000, TXT `api=1` and `id`, the same id as `daemon_id` of `GET /health`) and pairing with a code through the API: checked by hand. The mobile app on a real phone: checked at S0 (Samsung Galaxy S8), not rerun | **Enter the address by hand** (`<PC address>:8000`); else video. The QR code is shown on the TV but the app cannot scan it yet (#160) |
| 7 | 0:45 | B | A command relayed from the phone: pause and resume the movie playing on the TV | The app has no remote screen yet (#78, #158): its « Latency benchmark » page alternates pause and resume on the player through the daemon. The daemon relays the command (`POST /player/pause` with a device token answers `409` when no player is connected): checked by hand, not with a player | Video; or say it is the next story and show the latency figures of the [benchmark](mobile/latency-benchmark.md) |
| 8 | 0:00 | A | Theme switch | **Not on `dev`** (#154, #174 open): skip it unless merged before the follow-up | Show the [interface specification](design/ui-spec.md) and its tokens |
| 9 | 0:45 | A | Screen reader: NVDA reads the focused movie, the buttons of a detail page, the player controls | Checked with NVDA on 2026-10-26 on the S0 screens ([screen reader check](desktop/screen-reader-check.md)); the screens added since were not rerun with NVDA | Say what was checked and show the check page |

Total: 8 minutes, leaving 2 for questions in a 10-minute slot. Step 8 takes its minute only if a
theme story is merged.

## Rehearsal record

One full, timed rehearsal with the three members, on the demo PC and phone (#400). To fill:

| Date | Duration | Steps that failed | Fix or plan B used | Who fixes it, by when |
|---|---|---|---|---|
| | | | | |

## Feedback record template (#401)

Used **after** the follow-up: C notes during it, and the same day the record is written in a comment
on #198, grouped by theme. Each actionable item becomes an issue with the PO: a bug
([bug template](https://github.com/Zarrock77/EPIKODI-DVL/blob/dev/.github/ISSUE_TEMPLATE/bug.md)), a new
user story ([user story template](https://github.com/Zarrock77/EPIKODI-DVL/blob/dev/.github/ISSUE_TEMPLATE/user_story.md)),
or a change to the acceptance criteria of an existing story; each with its epic, labels, sprint and
milestone. The list goes to the next sprint planning.

Copy this into the comment on #198:

```
## Follow-up feedback (2026-12-..)

Present: ...   Reviewer(s): ...   Notes by: ...

### Product (features, demo)
| # | Remark or question | Actionable? | Issue |
|---|---|---|---|
| 1 | | yes / no (why) | #... (bug / new story / criteria of #...) |

### Accessibility
| # | Remark or question | Actionable? | Issue |
|---|---|---|---|

### Code, architecture, tests
| # | Remark or question | Actionable? | Issue |
|---|---|---|---|

### Project management, documentation, process
| # | Remark or question | Actionable? | Issue |
|---|---|---|---|

### Questions we could not answer
- ...

Brought to the sprint planning of: ...
```

## Feedback record (2026-12-09)

The follow-up took place on 2026-12-09, earlier than the milestone date. Remarks as the group noted
them, each actionable one with its issue (milestone v1.0.0, Sprint 5).

### Project management, documentation, process

| # | Remark | Actionable? | Follow-up |
|---|---|---|---|
| 1 | Summarise the use of AI: what was delegated to it or not, and why | yes | Done in this pull request: [`USE_OF_AI.md`](https://github.com/Zarrock77/EPIKODI-DVL/blob/dev/USE_OF_AI.md), linked from the README |
| 2 | Plan a demonstration that proves the connection of a device. Meaning to confirm with the reviewer: either the pairing of the phone, or a new NAS added as a source that the daemon connects to and scans for movies and series | yes | #492 (meaning to confirm in its first task), script in [defence demo](defence-demo.md): for the phone, pair it live at the defence and keep a proof (a recording, the daemon log line `device paired`); for a NAS, add the share live with « Test the connection » then « Add the share » ([sources](desktop/sources.md), #89) and show the index progress and the movies that appear |
| 3 | In the docs, use diagrams instead of the shell blocks | yes | #493: replace the text drawings and command-only explanations of the docs with diagrams |

## Known limits

- shortcut: the script and the status are written for `dev` on 2026-12-01; the PO updates the
  « State on `dev` » column and the status table with what is merged by 2026-12-12.
- The desktop and mobile apps were not driven by hand for this page: steps 2, 3, 5, 6 (app side), 7
  and 9 rely on the tests and on earlier checks, linked in each step. The rehearsal is the first run of
  the whole script.
- The rehearsal, the follow-up and its feedback need the three members: this page only prepares them.
