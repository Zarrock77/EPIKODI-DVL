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
The workflow uses no secret: nothing in it or in the packages comes from `.env` or holds a token.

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
- The `.deb` is for Ubuntu 24.04, Debian 12 and later; other distributions build from the sources.
- The smoke checks only test that the daemon answers; playback and the phone are tested by hand
  (#356).
