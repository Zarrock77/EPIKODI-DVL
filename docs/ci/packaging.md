# Packages

Part of the [code quality and CI documentation](README.md). The choices (formats, layout, daemon
lifecycle, version, signing) and their reasons are in
[ADR 0007](../adr/0007-packaging-and-daemon-lifecycle.md); installing a package is in the
[user guide](../user/install.md).

## The workflow

`.github/workflows/package.yml` (*Packages*) runs on every push to `main`, so on every merge into
`main`, and by hand (*Actions*, *Packages*, *Run workflow*, on any branch). It does not run on pull
requests. Its jobs:

| Job | Runner | What it does |
|---|---|---|
| Version | Ubuntu | Reads the version from `CHANGELOG.md` and names the artifacts (see [versioning](#versioning)) |
| Linux package | Ubuntu 24.04 | `scripts/build_exe.py`, `flutter build linux --release`, then `packaging/linux/build_deb.sh`. Smoke check: installs the `.deb` with `apt`, starts `dvl` under Xvfb and waits up to 60 s for `GET /health` of the daemon the app started |
| Windows installer | Windows | `scripts/build_exe.py`, the [`media_kit` archives](pipeline.md#the-media_kit-archives-on-windows), `flutter build windows --release`, `mediad.exe` copied next to `dvl.exe` (and a check that `libmpv-2.dll` is there), then Inno Setup. Smoke check: silent install into `C:\DVL smoke test\DVL` (a path with a space), starts `dvl.exe`, waits up to 60 s for `GET /health` |
| Android APK | Ubuntu | `flutter build apk --release` of `apps/mobile` (Java 17) |

Each package is uploaded as a workflow artifact (`actions/upload-artifact`, kept 90 days, the GitHub
default): open the run, *Artifacts* at the bottom of the summary. GitHub serves each one as a zip
that holds the package.

Pinned versions: Flutter and uv as in [the CI](pipeline.md#jobs), Inno Setup 6.7.1 (Chocolatey).
The workflow uses one secret, `BUNDLED_TMDB_TOKEN`: the TMDB token shipped in the daemon (see
[the TMDB token](#the-tmdb-token)). Nothing in it or in the packages comes from `.env`.

```mermaid
flowchart LR
  accTitle: From main to the packages
  accDescr: A push to main or a manual run starts the Version job, then three jobs build the Linux package, the Windows installer and the Android APK.
  push["Push to main<br/>or manual run"] --> version["Version"]
  version --> linux["Linux package"] --> deb[".deb"]
  version --> windows["Windows installer"] --> setup["setup.exe"]
  version --> android["Android APK"] --> apk[".apk"]
```

## Layout of a package

| | Linux `.deb` | Windows installer |
|---|---|---|
| App | `/opt/dvl/dvl`, `lib/`, `data/` (the Flutter bundle) | `C:\Program Files\DVL\dvl.exe`, DLLs, `data\` |
| Daemon | `/opt/dvl/mediad` | `C:\Program Files\DVL\mediad.exe` |
| libmpv | dependency `libmpv2` | `libmpv-2.dll` in the app folder |
| Start | `/usr/bin/dvl`, `/usr/share/applications/dev.mediacenter.dvl.desktop`, icon `dev.mediacenter.dvl` | Start menu « DVL », optional desktop icon, uninstall entry |

The app finds the daemon because it is in the folder of the app executable
([daemon command](../desktop/daemon-connection.md#the-daemon-command)), and starts it listening on
every interface so that the phone reaches it.

## Files

| File | Role |
|---|---|
| `.github/workflows/package.yml` | The workflow |
| `packaging/linux/build_deb.sh` | Builds the `.deb` from the Flutter bundle and `mediad`: `build_deb.sh <version> <bundle> <mediad> <output.deb>` |
| `packaging/linux/dev.mediacenter.dvl.desktop` | Menu entry; its name matches the GTK application id of the app |
| `packaging/windows/dvl.iss` | Inno Setup script: `iscc /DVersion=<x.y.z> /DBundle=<folder> /DOutputName=<name> dvl.iss`, written to `packaging/windows/Output/` |

Both outputs are ignored by git (`*.deb`, `packaging/windows/Output/`).

## The TMDB token

The Linux and Windows packages ship a TMDB token of the project, so that the posters come at the first
scan with nothing to set. Why, its risks and how to replace it: [ADR 0010](../adr/0010-shipping-a-tmdb-token.md).

- The two jobs give the repository secret `BUNDLED_TMDB_TOKEN` to their "Daemon executable" step only.
  `daemon/scripts/build_exe.py` writes it to `daemon/build/` (ignored), adds it to the executable next
  to `mediad/config.py`, and deletes that plain file after the build. The daemon uses it when
  `TMDB_READ_TOKEN` is unset ([configuration](../daemon/configuration.md)).
- The step prints `build_exe: the TMDB token of BUNDLED_TMDB_TOKEN is included` or
  `build_exe: no TMDB token included (BUNDLED_TMDB_TOKEN is not set)`, never the token. GitHub also
  masks the value of a secret in the logs.
- Without the secret (before it is added, a fork, the pull request CI, a local build) the build
  passes and its packages hold no token: the library works without information, as when run from
  the sources.
- The Android APK gets no token: the remote never calls TMDB.
- A local build with the token: set `BUNDLED_TMDB_TOKEN` for the build command only. The script
  never reads `TMDB_READ_TOKEN`, so a personal token set for development is not shipped. The token
  then stays in `daemon/dist/` and in the work files of PyInstaller in `daemon/build/`, both ignored.

Checked on 2026-12-22 on Windows 11, with a fake token: the executable holds
`mediad/bundled_tmdb_token`, no plain copy is left in `daemon/build/`, and neither the build output
nor the daemon log holds the token. Started without `TMDB_READ_TOKEN`, the daemon sent it to TMDB,
which refused the fake token (`401`). The executable built without the secret said `no_token`. The
packages built by the workflow with the real secret are not checked yet (#516).

## Build a package locally

Windows, from the repository root (Inno Setup 6 installed, for example
`winget install JRSoftware.InnoSetup`):

```
cd daemon && uv run python scripts/build_exe.py && cd ..
cd apps/desktop && flutter build windows --release --build-name=0.3.0 && cd ../..
copy daemon\dist\mediad.exe apps\desktop\build\windows\x64\runner\Release\
iscc /DVersion=0.3.0 /DBundle=%CD%\apps\desktop\build\windows\x64\runner\Release /DOutputName=dvl-local-setup packaging\windows\dvl.iss
```

From a deep folder (a git worktree), the Flutter build can fail on the path length: build from a
drive letter (`subst`, see [desktop run and test](../desktop/run-and-test.md)).

Linux (Ubuntu 24.04, with the build dependencies of the desktop app):

```
(cd daemon && uv run python scripts/build_exe.py)
(cd apps/desktop && flutter build linux --release --build-name=0.3.0)
packaging/linux/build_deb.sh 0.3.0 apps/desktop/build/linux/x64/release/bundle daemon/dist/mediad dvl-local.deb
sudo apt install ./dvl-local.deb
```

Android: `flutter build apk --release` from `apps/mobile`.

## Versioning

- The version is the first `## [x.y.z]` heading of `CHANGELOG.md`: the release pull request adds it
  before the merge into `main` (the tag comes after). A manual run on `dev` gets the last released
  version; the commit in the name tells the builds apart.
- Artifact names: `dvl-<version>-<commit>-linux-amd64.deb`,
  `dvl-<version>-<commit>-windows-x64-setup.exe`, `dvl-remote-<version>-<commit>-android.apk`.
- Flutter gets `--build-name=<version>` and `--build-number=<run number>` (the Android
  `versionCode`, the Windows file version).

## Checked on 2026-12-01 (before the first run)

On the development machine (Windows 11), from the commands above: the installer (45 MB) was built,
installed silently for the current user into a folder whose path holds a space, `dvl.exe` started
its bundled `mediad.exe` and `GET /health` answered after 4 s; closing the app left no `mediad`
process, and the uninstaller removed the folder. The `.deb` was assembled in WSL Ubuntu 24.04 with
the Linux `mediad` and a placeholder app: its contents are as above and `apt` resolves its
dependencies. `flutter build apk --release` gave a 48.5 MB APK (not installed on a phone yet). The
full Linux package and the workflow itself only run once pushed.

## Clean-machine test (#356)

What the story asks: « the package installs and starts on a clean machine (tested) ». Take the three
artifacts of **one** run of *Packages* on `main`.

Machines: Windows in Windows Sandbox or a fresh VM, Linux in a fresh Ubuntu 24.04 LTS VM; nothing of
the project installed (no Python, uv, Flutter or mpv). An Android phone on the same Wi-Fi as the
machine (a VM needs a bridged network adapter, or mDNS will not reach the phone).

On each OS:

1. Install the package ([user guide](../user/install.md)). Note the warnings shown (SmartScreen,
   firewall).
2. Start DVL from the Start menu or the applications menu. Pass: the startup screen, then the
   library, without the « daemon is not available » screen.
3. Add a local folder of free media (for example the [demo library](../demo-library/install.md),
   copied onto the machine) and play a video. Pass: the picture and the sound. With packages built
   with the TMDB secret, on a machine without `TMDB_READ_TOKEN`: the posters appear once the scan is
   over ([the TMDB token](#the-tmdb-token)).
4. Install the APK on the phone, open it. Pass: the PC appears in the list of the discovery screen,
   and pairing with the code shown by DVL succeeds.
5. Close DVL. Pass: no `mediad` process left (Task Manager, or `pgrep mediad`).
6. Uninstall. Note what is left (`~/.mediad` is expected to stay).

Windows, standard user account (no admin rights): install « only for me », then run steps 2 to 4.
Expected: the firewall prompt asks for an administrator; note whether the phone finds DVL without one.

Debian 12 (glibc 2.36, older than the 2.39 of the Ubuntu 24.04 build runner): once installed, check
the newest glibc symbol the binaries need; 2.36 or lower means the package can run there, then run
steps 2 to 6 as on Ubuntu:

```
objdump -T /opt/dvl/dvl /opt/dvl/lib/*.so /opt/dvl/mediad | grep -o 'GLIBC_2\.[0-9]*' | sort -uV | tail -1
```

Each failure gets a bug issue (bug template), linked in the table below.

### Clean-machine results

| Date | Who | OS and version | Package | Install | Start and daemon | Playback | Phone (mDNS, pairing) | Left after uninstall | Bugs |
|---|---|---|---|---|---|---|---|---|---|
| | | Windows (Sandbox or VM) | | not run yet | | | | | |
| | | Windows, standard user, « only for me » | | not run yet | | | | | |
| | | Ubuntu 24.04 LTS (VM) | | not run yet | | | | | |
| | | Debian 12 (VM), newest glibc symbol: | | not run yet | | | | | |

Phone used for the APK (model, Android version): not run yet.

## Known limits

- shortcut: no Deno runtime in the packages yet; the workflow adds it next to `mediad` once #381 pins
  its version (ADR 0007).
- shortcut: the APK is signed with the debug key of the runner, so the APK of one run does not
  update the APK of another: uninstall the old one first. A release key in GitHub secrets replaces it
  (ADR 0007, section 5).
- No code signing certificate: SmartScreen warns about an unknown publisher (« Windows protected your
  PC », *More info*, *Run anyway*).
- The first start of the daemon on Windows shows the firewall prompt; it must be allowed on private
  networks for the phone to connect.
- The `.deb` is for Ubuntu 24.04 and later; Debian 12 is not checked yet (see the clean-machine
  test), and other distributions build from the sources.
- The smoke checks only test that the daemon answers; playback, the posters and the phone are tested
  by hand (#356).
- One TMDB token for every package: if TMDB blocks it, no package gets new information until a new
  one is built with a new token ([ADR 0010](../adr/0010-shipping-a-tmdb-token.md#replacing-the-token)).
