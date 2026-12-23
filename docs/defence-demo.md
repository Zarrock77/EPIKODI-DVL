# Defence demo script: connecting a device live

The part of the defence demo that proves a device connects to the media center. User story #492,
from a remark of the [December follow-up](december-follow-up.md#feedback-record-2026-12-09). It
adds to the [December demo script](december-follow-up.md#demo-script-8-minutes-plan-b-for-each-step)
(#198), whose roles and setup checklist apply.

## The remark: not confirmed yet

« Plan a demonstration that proves the connection of a device » can mean the pairing of the phone,
or a new NAS added as a source. **The reviewer has not been asked yet**, so both cases are prepared
and both are shown unless the answer says otherwise (#494).

| Asked on | Reviewer | Answer | Cases kept |
|---|---|---|---|
| | | | A and B until answered |

## Before the jury arrives

On top of the [December checklist](december-follow-up.md#setup-checklist). Start the daemon by hand,
not from the app: its log is the proof, and the installed package shows none. From the root of the
repository, in PowerShell:

```powershell
# terminal 1: the daemon, its log on screen and in a file
$env:MEDIAD_LOCAL_TOKEN = [guid]::NewGuid().ToString('N')   # never displayed
$env:MEDIAD_HOST = "0.0.0.0"
Start-Process powershell          # opens terminal 2, which inherits both variables
cd daemon
cmd /c "uv run python -m mediad 2>&1" | Tee-Object -FilePath "$HOME\dvl-defence.log"
```

```powershell
# terminal 2: the desktop app, which finds that daemon and does not start another
cd apps/desktop
flutter run -d windows
```

The daemon does not read `daemon/.env` by itself: for posters, use
`uv run --env-file .env python -m mediad` in the line of terminal 1.

- [ ] Phone: `flutter run --dart-define=DVL_DEV_TOOLS=true` from `apps/mobile`. The released APK
      has no « Latency benchmark » page, which step A4 needs while #161 is not merged.
- [ ] The phone is **not paired**: on the TV, Settings, « Devices and remote », revoke it; on the
      phone, « Forget this media center ». Pairings are kept across restarts.
- [ ] Case B: the source to add is **not in the list** (Settings, « Sources », remove it), its share
      is running, its address, user name and password are on a note that the jury does not see.
- [ ] Demo share for case B: library installed, login in `daemon/.env`, `docker compose up -d --wait`
      from `daemon/` ([demo network share](demo-library/share.md)).
- [ ] Order: if both cases are shown, run **case B first**, so that step A4 plays a film of the share
      just added. If only case A is kept, add the share beforehand.
- [ ] Phone device name: keep « My phone » (it is written in the log).

## Case A: the phone is paired live

About 1 min 30. Roles: [A at the TV, B with the phone, C for the time](december-follow-up.md#roles).

| # | Who | Do | The jury sees | Plan B |
|---|---|---|---|---|
| A1 | A | Settings, « Devices and remote »: no phone listed. « Pair a phone » | The 6-digit code, the QR code, the daemon address | No QR code: `MEDIAD_HOST` is missing, the code still works |
| A2 | B | In the app, « Scan the QR code », check the address shown, « Pair » | The remote opens, « Connected » | Camera fails: tap « Media daemon » in the list, type the code. Empty list: « Enter the address by hand », `<PC address>:8000` (`ipconfig`). Code expired: « New code » on the TV |
| A3 | A, C | A closes the dialog: the phone is in the list. C shows terminal 1 | The line `device paired: <id> 'My phone' from <phone address>` | Recording |
| A4 | A, B | A plays a film. B: Settings, « Latency benchmark », « Start » | The film on the TV pauses and resumes, driven by the phone, 50 times in a few seconds | Recording |

**A4 is a stand-in.** The remote tab of the app is still empty (#161, open): the only command a
phone can send to the TV from the app is the pause and resume of the
[latency benchmark](mobile/latency-benchmark.md). Once #161 is merged, replace A4 with pause and
resume from the « Remote » tab and drop the `--dart-define`.

## Case B: a network share is added live

About 1 min 30.

**Which share?** A real NAS that speaks WebDAV, on the same network, proves a device connects: use
it if the group has one (not tried yet). Otherwise the [demo share](demo-library/share.md) on the
demo PC, at `http://127.0.0.1:8080/media`: it has a login and behaves like a NAS, but it is **not a
separate device**, and the presenter says so. It listens on the PC only; serving it from a second
computer is a decision of the group, not prepared here.

| # | Who | Do | The jury sees | Plan B |
|---|---|---|---|---|
| B1 | A | Show Movies, then Settings, « Sources », « Manage the sources »: the share is not there | The library without it | |
| B2 | A | « Add a source », « A network share (WebDAV) »: address, user name, password, name « Demo NAS », « Test the connection » | « The connection works » | « Login refused »: retype. « Unreachable »: switch to the demo share (NAS) or restart it |
| B3 | A | « Add the share » | The source with « Scan running: N files found so far », then « Scan done ». The full demo library (68 files) took 16 s and showed it; a few files are indexed in about a second, and « Scan running » may then never show | Recording |
| B4 | A | Back to Movies and Series | The movies and series of the share | « Scan done » but nothing new: the files are already in the library from another source |
| B5 | C, B | C shows terminal 1; B opens Settings on the phone | `source added: …` then `index …: N files, …`; the source listed on the phone | Recording |

## Proof of the connection

Kept from a run on the real devices (#495). **Not recorded yet.**

### What the recording shows

One shot with the TV and the phone both in the frame (filmed by a third device), in one take per
case, then the terminal of the daemon.

| Case | The recording shows, in this order |
|---|---|
| A, phone | No phone listed on the TV; the code and QR code; the phone scans and pairs; the phone listed on the TV; the film paused and resumed from the phone; the line `device paired` |
| B, NAS (if kept) | The library without the share; « Test the connection »; « Add the share »; the scan state (« Scan running: N files found so far », then « Scan done »); the movies that appear; the lines `source added` and `index …: N files` |

The repository and its issues are public. Before publishing, check the video: no token, password or
pairing code still valid (a code is dead once used, and after 2 minutes), no `.env`, no
notification, Wi-Fi password, personal folder name or face of someone who did not agree.

### The daemon log lines

The full log holds the address and folder names of the share (`httpx` request lines): **never
publish the whole file**. Extract the three kinds of lines only:

```powershell
Select-String -Path "$HOME\dvl-defence.log" -Pattern 'device paired|source added|mediad: index \d' |
  ForEach-Object Line
```

They hold no token and no code: a device id, the device name, the private address of the phone, a
source number and counts.

### Where it is kept

| Proof | Kept in | State |
|---|---|---|
| Recording, case A | A comment on #495 (or a link there if the file is too large), and a copy on the demo PC and the USB key, as the plan B of steps A3 and A4 | To record |
| Recording, case B | Same | To record |
| Log lines | Pasted below, and in the same comment | To copy |

```text
(paste the extracted lines of the recorded run here)
```

## Rehearsal record

On the demo PC and phone, with the three members (#494). **Not done yet.**

| Date | Case | Duration | Steps that failed | Fix or plan B used | Who fixes it, by when |
|---|---|---|---|---|---|
| | | | | | |

## What was checked, and what was not

- Checked on 2026-12-14, on an isolated daemon (loopback, mDNS off), through the API: a pairing
  writes `device paired: … 'My phone' from 127.0.0.1`; a share with a login passes the check, is
  added and indexed (23 empty files in 0.4 s) and writes `source added` and `index …`.
- Checked on 2026-12-23, Windows PowerShell 5.1: the commands of terminal 1 (on port 18000, with a
  temporary database, loopback and mDNS off) write the log file, and the extraction returns the
  `device paired`, `source added` and `index` lines; neither the token nor the code is in the file.
- Checked on 2026-12-23 with both apps: the desktop app on Windows 11 (its daemon on port 18000) and
  the phone app on an Android emulator. Case A with the address typed by hand, steps A1 to A4 (50
  commands in about 5 s, the film playing on the TV); case B with the full demo library served by
  `demo_webdav.py` behind a login, steps B1 to B5.
- Not checked: the QR scan, discovery and the phone over Wi-Fi, a real phone, a real NAS, the Docker
  share, terminal 2 without its `DAEMON_URL`, the NVDA announcements. The rehearsal is their first run.
- Windows firewall may block discovery on a Wi-Fi marked « public »: the address typed by hand
  still works.
