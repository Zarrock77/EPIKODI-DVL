# ADR 0007: Packaging and daemon lifecycle once installed

- **Status**: accepted on 2026-12-02 by the group, in pull request #413
- **Date**: 2026-12-01
- **Decision makers**: the group: Jean-Jacques Delegue (`Zarrock77`), Stanislas (`stanislas-vaudois`),
  Côme le Masne de Chermont (`comelemasnedechermont`)
- **Depends on**: ADR 0002 (rule 5: the desktop app starts the daemon), ADR 0004 (local token),
  ADR 0005 (data folder), ADR 0006 (Deno shipped next to the daemon)
- **Unblocks**: #353 (Linux package), #354 (Windows package), #355 (Android APK)

## Context

User story #54 asks for an installable package of the media center on every merge into `main`, on
Linux and on a second OS, with the daemon inside, and for an Android APK of the remote control. Until
now the CI builds every part and throws the result away
([pipeline](../ci/pipeline.md#known-limits)).

What exists: `daemon/scripts/build_exe.py` makes one `mediad` executable with PyInstaller (no
cross-compilation, so it is built on each OS); the desktop app looks for `mediad` in the folder of its
own executable and starts it ([daemon connection](../desktop/daemon-connection.md#the-daemon-command));
`media_kit` ships libmpv as DLLs on Windows and uses the system libmpv on Linux; the daemon keeps its
data in `~/.mediad/`. Windows is the OS the group develops on, so it is the second OS.

Constraints: a clean machine (no Python, Flutter or mpv), built in GitHub Actions without paid tools,
no secret in the repository, the product name DVL and never « Kodi » or « Epitech » (`CLAUDE.md`).

## Formats compared

Linux:

| | AppImage | Flatpak | .deb |
|---|---|---|---|
| Clean machine | Needs FUSE 2, missing on a fresh Ubuntu 24.04 (`libfuse2t64` to install first) | Needs Flatpak and a runtime download (hundreds of MB) | `apt install ./dvl.deb` pulls libmpv and GTK from the distribution |
| libmpv | To bundle, with its codecs (linuxdeploy) | Bundled in the manifest, built from source | System package `libmpv2`, as `media_kit` expects |
| Size | Largest (libmpv and its tree) | Smallest file, largest install | About 25 MB of daemon plus the Flutter bundle |
| Build in Actions | linuxdeploy and plugins to pin | flatpak-builder, a manifest per dependency | `dpkg-deb`, already on the runner |
| Uninstall | Delete the file | `flatpak uninstall` | `apt remove dvl` |
| Update | Replace the file | `flatpak install` again | `apt install` the new file |
| Reach | Any distribution | Any distribution with Flatpak | Debian, Ubuntu and their derivatives only |

Windows:

| | Zip | Inno Setup installer | MSI (WiX) |
|---|---|---|---|
| Clean machine | Unzip anywhere, no shortcut | Start menu entry, uninstall entry in Settings | Same as Inno Setup |
| Build in Actions | Nothing to add | `choco install innosetup` (free), one `.iss` script | WiX toolset, more XML, component GUIDs |
| Uninstall | Delete the folder | Settings, Apps | Settings, Apps |
| Update | Unzip over it, by hand | Installing again replaces the files (same `AppId`) | Needs an upgrade code and versioned components |
| Size | Same files | Compressed (45 MB measured) | Compressed |

## Decision

### 1. Formats

- **Linux: a `.deb`** for Ubuntu 24.04 and later (it ships `libmpv2` and GTK 3). It is built on
  Ubuntu 24.04 (glibc 2.39); Debian 12 (glibc 2.36) also ships `libmpv2`, but is only supported once
  the clean-machine test (#356) shows that no binary needs a newer glibc.
  libmpv is a **system dependency** (`Depends: libgtk-3-0t64 | libgtk-3-0, libmpv2`), not bundled.
  Built by `packaging/linux/build_deb.sh`.
- **Windows: an Inno Setup installer** (`packaging/windows/dvl.iss`), for all users by default
  (`C:\Program Files\DVL`), with an « only for me » choice that needs no admin rights.
- **Android: a release APK** (`flutter build apk --release`: compiled ahead of time, small and fast).

### 2. Installed layout

| | Linux | Windows |
|---|---|---|
| App folder | `/opt/dvl/` (Flutter bundle: `dvl`, `lib/`, `data/`) | `C:\Program Files\DVL\` (`dvl.exe`, Flutter and `media_kit` DLLs, `data\`) |
| Daemon | `/opt/dvl/mediad`, next to the app | `mediad.exe` next to `dvl.exe` |
| Deno (ADR 0006) | `/opt/dvl/deno`, next to `mediad` | `deno.exe` next to `mediad.exe` |
| libmpv | System package `libmpv2` | `libmpv-2.dll` from `media_kit`, in the app folder |
| Start | `/usr/bin/dvl` (link), `dev.mediacenter.dvl.desktop`, icon in `hicolor` | Start menu entry « DVL », optional desktop icon |
| Licences | Flutter writes the notices of every Dart package in `data/flutter_assets/NOTICES.Z` | Same file |

- Deno is downloaded in the packaging workflow from its official release at the version pinned by
  #381, checked against its checksum, and placed next to `mediad`. Nothing is downloaded at run time.
  Its MIT licence goes next to it.
- No font is bundled today (the app uses the Material icons, in the notices). The demo media are
  never shipped (`CLAUDE.md`).
- The app executable is named `dvl` (`BINARY_NAME`), its window title is « DVL », its icon is
  `docs/design/logo/png/dvl.ico` on Windows and `icon-dark-256.png` on Linux ([logo](../design/logo.md)).

### 3. Daemon lifecycle once installed

- **The desktop app starts and stops the daemon** (ADR 0002 rule 5, `DaemonLauncher`): no system or
  user service. The daemon runs while DVL is open; the phone can only reach it then. This keeps one
  code path for development and for the installed product, and nothing to register with systemd or
  the Windows service manager.
- **Network**: the bundled daemon listens on every interface (`MEDIAD_HOST=0.0.0.0`) so that the
  phone reaches it; `DaemonLauncher` sets it when it starts the `mediad` next to the app and
  `MEDIAD_HOST` is not in its environment. The sources started through `uv` keep the loopback default.
  Every route but `/health` and pairing is authenticated (ADR 0004).
- **Windows firewall**: the first start of `mediad.exe` on a private network shows the Windows
  firewall prompt for the API port (8000) and mDNS. The user allows private networks once. The
  installer adds no firewall rule: the prompt says what is opened, and an uninstall leaves no rule
  behind.
- **Local token**: generated by the app at each start and given to the daemon through its
  environment, never written on disk (ADR 0004). Nothing to install or remove.
- **Data folder**: `~/.mediad/` (`%USERPROFILE%\.mediad\` on Windows): database, image cache, paired
  devices. It belongs to the user, not to the package: an uninstall leaves it, so a reinstall keeps
  the library and the paired phones. The [user guide](../user/install.md) says how to delete it.
- **Two versions**: one install per machine. Installing again replaces the files (same Debian
  package name, same Inno Setup `AppId`); the database is migrated forward at the next start
  (ADR 0005), and an older daemon refuses a newer database. A DVL already running holds port 8000:
  the second app reuses that daemon (ADR 0002) or says it refuses its token.

### 4. Artifact names and version

- Names: `dvl-<version>-<commit>-linux-amd64.deb`, `dvl-<version>-<commit>-windows-x64-setup.exe`,
  `dvl-remote-<version>-<commit>-android.apk`. `<commit>` is the short commit of the build.
- **Version**: the first `## [x.y.z]` section of `CHANGELOG.md`. The release pull request adds it
  before it is merged into `main`, and the tag comes only after the merge, so the tag cannot be read
  by the build of the merge. It is passed to Flutter as `--build-name`; the build number is the
  workflow run number (it grows, as the Android `versionCode` must).

### 5. Android signing

- Today: the release APK is signed with the **debug key of the runner** (the Flutter template), so it
  installs from « unknown sources », but an APK of one run cannot update the APK of another run:
  uninstall first.
- When the group creates a release key: the keystore, base64-encoded, and its passwords go in GitHub
  secrets (`ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`,
  `ANDROID_KEY_PASSWORD`). The job decodes the keystore into the runner's temporary folder, writes
  `android/key.properties` there, and `build.gradle.kts` signs the release with it when the file
  exists. Neither file is ever committed; gitleaks keeps checking.

### 6. When

The packaging workflow (`.github/workflows/package.yml`) runs on every push to `main`, that is every
merge into `main`, and by hand. Not on pull requests: the three builds take long and the pull request
CI already builds each part.

## Alternatives considered

| Option | Why not |
|---|---|
| AppImage | Needs FUSE 2, not installed on a fresh Ubuntu 24.04, so it fails the clean-machine test without a manual step; bundling libmpv and its codecs is work the group cannot check on every distribution |
| Flatpak | A manifest per native dependency, a large runtime download, and the daemon would be sandboxed away from the media folders the user adds |
| Zip on Windows | No Start menu entry, no uninstall entry, no update by installing again |
| MSI (WiX) | Same result as Inno Setup with more to write and to explain |
| Daemon as a system or user service | Two code paths to test, and a daemon running with no player and no one to see its errors; ADR 0002 already decides that the app starts it |
| Firewall rule added by the installer | Opens the port silently, and must be removed on uninstall; the system prompt does the same with the user's consent |
| Version from the git tag | The tag is created after the merge into `main`, so the build of the merge would carry the previous version |

## Consequences

Positive:
- Anyone installs DVL without a toolchain, from the artifacts of a run of the *Packages* workflow.
- The installed app and the development setup start the daemon the same way.
- No secret is needed to build any package today.

Negative:
- The `.deb` only covers Debian-based distributions (the group tests on Ubuntu); Arch, Fedora or
  others build from the sources ([desktop run and test](../desktop/run-and-test.md)).
- No code signing certificate: Windows SmartScreen warns about an unknown publisher at the first
  start of the installer.
- The phone reaches the daemon only while the desktop app is open.
- An « only for me » install needs no admin rights, but allowing `mediad.exe` in the Windows
  firewall prompt does: on a standard user account the phone cannot reach DVL until an
  administrator allows it.
- The APKs of two runs do not update each other until a release key exists.

## To validate

- The packages install and start on clean machines (#356), results in [packaging](../ci/packaging.md#clean-machine-results).
- The licence of the libmpv build of `media_kit` and the notice it needs in the packages.
- Deno starts from the installed layout once #381 is merged (ADR 0006, « To validate »).

## Related decisions

- ADR 0002: daemon and clients architecture (rule 5, lifecycle).
- ADR 0004: pairing and authentication (local token, device tokens).
- ADR 0005: data storage (data folder, migrations).
- ADR 0006: extension runtime (Deno next to the daemon).
