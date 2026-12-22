# Getting started

From a fresh clone to a video playing and a phone paired. Three paths, from the shortest to the
longest. Each ends with what you should see, so you know when it worked.

Everything here was run on **Windows 11**. Linux and macOS are not checked (the commands for the
daemon should be the same, the desktop app has not been built there). The commands are PowerShell
unless a block says otherwise. For the details of each component, see the
[daemon](daemon/README.md), [desktop app](desktop/README.md) and [mobile app](mobile/README.md) pages.

The three paths differ by where the remote runs, so by the address that reaches the daemon:

| Path | Remote | Address of the daemon for it | `MEDIAD_HOST` |
|---|---|---|---|
| 1 | none: desktop app only | `127.0.0.1:8000` (the desktop app) | default |
| 2 | Android emulator on the PC | `10.0.2.2:8000` | default |
| 3 | phone on the same Wi-Fi | `<PC address>:8000` | `0.0.0.0` |

```mermaid
flowchart LR
  accTitle: What runs where in the three paths
  accDescr: The desktop app starts the daemon on the PC. An emulator reaches it at 10.0.2.2, a phone at the address of the PC. The demo share of path 1 runs on the PC too.
  subgraph pc["PC"]
    desktop["Desktop app"] -->|"starts, 127.0.0.1:8000"| daemon["Daemon"]
    daemon -->|"127.0.0.1:8080"| share["Demo share<br/>(path 1)"]
    emulator["Path 2: emulator"]
  end
  phone["Path 3: phone"]
  emulator -->|"10.0.2.2:8000"| daemon
  phone -->|"PC address:8000 over Wi-Fi"| daemon
```

## What you need

| Tool | Needed for | Version used by the author | Notes |
|---|---|---|---|
| [uv](https://docs.astral.sh/uv/) | the daemon | 0.9.28 | `uv sync` also downloads a Python if you have none; the daemon needs Python 3.12 or later; `daemon/.python-version` makes uv use 3.14 (3.15 has no pyyaml wheel yet, and building it needs the C++ build tools) |
| [Flutter](https://docs.flutter.dev/get-started/install) | desktop and mobile apps | 3.47.7 (stable) | `flutter doctor` must show no error for Windows (and Android for the mobile app) |
| Android Studio | the mobile app only | version not recorded | with the two extra Android tools below |
| Docker | optional | 29.9.2 | only to run the daemon in a container |

No account and no API key is needed to run the prototype. Only the packages carry the TMDB token of
the project ([ADR 0010](adr/0010-shipping-a-tmdb-token.md)): run from the sources, a free personal
TMDB token adds posters and ratings, see
[your own TMDB token](user/film-information.md#your-own-tmdb-token-optional). Never put it in the
repository.

### Android toolchain (mobile app only)

Installing Android Studio is not enough to build the app. Two things must be added by hand, in
Android Studio, *SDK Manager*:

1. **SDK Tools → Android SDK Command-line Tools (latest).** Without it, `flutter doctor
   --android-licenses` answers `Android sdkmanager not found`. Once installed, the command may answer
   that the option is no longer needed: that is fine, check with `flutter doctor`.
2. **SDK Tools → tick *Show Package Details* → NDK (Side by side)**, the version named by the Gradle
   error (`did not install NDK 28.2.13676358` with Flutter 3.47.7). Gradle tries to install it
   itself through the old `sdkmanager` and fails.

`adb` is not on the `PATH`: it lives in `%LOCALAPPDATA%\Android\Sdk\platform-tools`. Check the whole
chain with `cd apps/mobile; flutter build apk --debug`, which ends with `Built ...app-debug.apk`.

## Path 1: the desktop app alone (5 minutes)

Two terminals, from the repository root.

```powershell
# terminal 1: the free demo library (286 MB, about a minute), served on http://127.0.0.1:8080/media
cd daemon
uv sync
uv run python scripts/install_demo_library.py --reduced
uv run python scripts/demo_webdav.py
```

```powershell
# terminal 2: the desktop app, which starts the daemon itself
cd apps/desktop
flutter pub get
flutter run -d windows
```

The first start compiles for a few minutes. Then, in the window:

1. The library is empty: choose « Add a source », then « A network share (WebDAV) », and « Add the share »
   (the address `http://127.0.0.1:8080/media` is the default value; see [adding a network share](user/network-share.md)).
2. The library lists the demo titles. Arrow keys move, Enter opens the details.
3. Open a film and play it. The install step put free media with their `LICENCES.md` in
   `daemon/media-demo/` (git-ignored); without `--reduced` it installs the whole library (2.9 GB).
   Skipping it leaves empty files that list but do not play
   ([install the demo library](demo-library/install.md)).
   Playing uses libmpv through `media_kit`, never a browser player.

You should see: the daemon started by the app (its log lines appear in terminal 2), the list, and a
video playing full screen with an overlay once a real file is there. Closing the window stops the
daemon the app started.

## Path 2: the mobile app on an Android emulator (no phone needed)

The emulator is behind a virtual network that does not carry mDNS, so the app cannot find the daemon
by itself: you type its address. From the emulator, the PC is `10.0.2.2`, and the daemon can stay on its
default loopback address.

1. Start Path 1 (desktop app open, daemon running).
2. Start an emulator. On Windows the default graphics mode left the emulator `offline` during the
   author's tests, this one works:

   ```powershell
   & "$env:LOCALAPPDATA\Android\Sdk\emulator\emulator.exe" -list-avds
   & "$env:LOCALAPPDATA\Android\Sdk\emulator\emulator.exe" -avd <name> -gpu swiftshader_indirect
   ```

   Wait for the home screen, then a few more seconds: the network of the emulator is not ready right
   after boot.
3. `cd apps/mobile; flutter run` (add `-d <id>` if `flutter devices` lists several).
4. In the phone app, tap **Enter the address by hand**, type `10.0.2.2:8000`, tap **Connect**.
5. In the desktop app, click **Pair a phone**: a 6-digit code appears (valid 120 s, single use). Type
   it in the phone app, keep or change the device name, tap **Pair**.

You should see: the sources of the daemon listed on the phone ("Paired. No source is registered..."
if you did not add one in Path 1), and `device paired: ... 'My phone' from 127.0.0.1` in the daemon log.
Checked by hand on 2026-10-25, with the daemon started from a terminal instead of the desktop app.

## Path 3: a real phone on the same Wi-Fi (the demo setup)

This is the path of the defense: the TV is the PC, the remote is the phone.

1. **Make the daemon listen on the network.** The default `127.0.0.1` cannot be reached from another
   device, and the phone would see a daemon it cannot connect to. Set, in the terminal that starts the
   desktop app:

   ```powershell
   $env:MEDIAD_HOST = "0.0.0.0"
   cd apps/desktop
   flutter run -d windows
   ```

   The daemon the app starts inherits this variable. Use `0.0.0.0` and not the LAN address of the PC:
   with a LAN address the daemon stops listening on `127.0.0.1`, and the desktop app, which asks
   `127.0.0.1`, no longer finds it (it then waits 30 s and reports that the daemon did not answer).
   Every request is authenticated, so exposing the port does not give access without a code or a token.
2. The first time, Windows may ask whether `python.exe` can talk on the network: allow **private
   networks**. Without it the phone sees the daemon and cannot reach it.
3. **Phone**: enable *Developer options → USB debugging*, plug it in, accept the *Allow USB debugging?*
   dialog on the phone. Check with `& "$env:LOCALAPPDATA\Android\Sdk\platform-tools\adb.exe" devices`:
   the phone must say `device`, not `unauthorized`.
4. `cd apps/mobile; flutter run`. The phone and the PC must be on the **same Wi-Fi network** (a guest
   network or a box with client isolation blocks them).
5. The phone app lists **Media daemon** with the LAN address of the PC. Tap it. If the list stays empty
   for a few seconds, use **Enter the address by hand** and type `<PC address>:8000` (`ipconfig`).
6. In the desktop app, **Pair a phone**, type the code on the phone, **Pair**.

You should see: the sources of the daemon on the phone, and `device paired: ... from 192.168.x.x`
in the daemon log.

**About the address check.** The phone shows the address it connected to and warns to compare it with
the one on the TV, because a fake service on the Wi-Fi could answer instead of the daemon. The desktop
dialog shows the address *the app itself* uses, `127.0.0.1:8000`, so the two cannot be compared
literally. Compare the phone's address with the one `ipconfig` gives for the PC.

What was checked for this path, and what was not:

- Checked on 2026-10-25: with `MEDIAD_HOST=0.0.0.0`, the daemon answers on `127.0.0.1` and on the LAN
  address of the PC, and announces the LAN address over mDNS (read with a `zeroconf` browser).
- Checked on 2026-10-21: discovery, then pairing, on a Samsung Galaxy S8 on the same Wi-Fi, with the
  daemon bound to the LAN address and started by hand.
- **Not checked**: the whole of Path 3 in one go, with the desktop app starting a daemon bound to
  `0.0.0.0`, and a phone connecting to it. The first person to do it should report here.

## When it does not work

| What you see | Likely cause | What to do |
|---|---|---|
| Desktop: "the daemon did not answer within 30 s" | `uv` is not on the `PATH`; port 8000 taken; `MEDIAD_HOST` set to a LAN address | run `uv run python -m mediad` from `daemon/` and read the error; use `0.0.0.0` |
| Desktop: the daemon is unreachable but another daemon runs | an old daemon with another token | stop it, or start the app with the same `MEDIAD_LOCAL_TOKEN` in its environment |
| Phone: the list stays empty | multicast blocked (emulator, box with client isolation, school Wi-Fi), or Wi-Fi off | **Enter the address by hand** |
| Phone: a daemon is listed but "unreachable" | the daemon listens on `127.0.0.1` only (no `MEDIAD_HOST`); Windows firewall; client isolation | set `MEDIAD_HOST=0.0.0.0`, allow private networks; open `http://<PC address>:8000/health` in the phone's browser: `{"status":"ok"}` means the network path is fine |
| Phone: "Code refused" | the code is wrong, older than 2 minutes or already used | click **Pair a phone** again for a new code |
| Phone: "Too many wrong codes" | 5 wrong codes from this address | wait the time shown (5 minutes), then use a new code |
| Phone: "no longer paired" | the phone was revoked, or the daemon started with another database (`MEDIAD_DB`) | pair again |
| `adb devices` says `unauthorized` | the debugging dialog was not accepted | unplug, replug, accept; or *Revoke USB debugging authorizations* in Developer options and retry |
| `adb devices` lists nothing | charge-only cable or USB mode | USB mode *File transfer* |
| Emulator stays `offline` | graphics mode | start it with `-gpu swiftshader_indirect`; to stop it, `taskkill /F /IM qemu-system-x86_64.exe` |
| `flutter doctor --android-licenses`: sdkmanager not found | Command-line Tools missing | see *Android toolchain* above |
| Gradle: `did not install NDK ...` | NDK missing | see *Android toolchain* above |

Daemon events (pairing, refusals, revocations, scans) are logged without any token, code or password:
read them in the terminal that runs the daemon, see [the logging page](daemon/configuration.md).

## Tests

```powershell
cd daemon; uv run pytest             # 154 tests, offline
cd apps/desktop; flutter analyze; flutter test
cd apps/mobile; flutter analyze; flutter test
```

No network, no TMDB token and no device is needed.

## What is missing here

- A one-command install and a one-command test for the whole repository, and the CI: not written yet.
- The "newcomer test" asked by the brief (a stranger runs the project in 15 minutes from the README):
  not done. This page was written by someone who already had the project working, so it probably
  forgets a step. Whoever follows it first, please fix it where it is wrong.
- Linux and macOS.
