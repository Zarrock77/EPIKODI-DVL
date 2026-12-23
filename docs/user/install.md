# Installing DVL

Part of the [user guide](README.md). DVL is two apps: the **media center** on the living-room PC
(Windows or Linux), which plays the media, and the **remote control** on an Android phone. Both are
built on every merge into `main`; how they are built is in [packages](../ci/packaging.md).

## Download the packages

On GitHub, open *Actions*, then the workflow *Packages*, then its latest successful run on `main`.
At the bottom of the run summary, *Artifacts* lists three downloads (a GitHub account is needed):

| Download | For |
|---|---|
| `dvl-<version>-<commit>-windows-x64-setup.exe` | Windows 10 or 11, 64-bit |
| `dvl-<version>-<commit>-linux-amd64.deb` | Ubuntu 24.04 or later, 64-bit |
| `dvl-remote-<version>-<commit>-android.apk` | An Android phone |

Each download is a zip: extract the file inside it.

## Windows

**Install**: run `dvl-…-setup.exe`. Windows SmartScreen may say « Windows protected your PC »,
because the installer is not signed with a certificate: choose *More info*, then *Run anyway*. The
installer asks whether to install for all users (`C:\Program Files\DVL`, administrator rights) or
only for you (no rights needed), and offers a desktop icon.

**Start**: *DVL* in the Start menu.

**Update**: run the installer of the new version; it replaces the old one and keeps your library.

**Uninstall**: *Settings*, *Apps*, *Installed apps*, *DVL*, *Uninstall*.

## Linux

**Install**, from the folder of the file:

```
sudo apt install ./dvl-<version>-<commit>-linux-amd64.deb
```

`apt` also installs libmpv and GTK if they are missing. **Start**: *DVL* in the applications menu, or
`dvl` in a terminal. **Update**: the same command with the new file. **Uninstall**:
`sudo apt remove dvl`.

## First launch

DVL opens full screen and starts its daemon, the background program that holds the library and
that the phone talks to. « Starting the daemon, this takes a few seconds » shows for a moment, then
the library. If « The daemon is not available » shows instead, its message says why, with *Retry*
and *Quit*.

On Windows, the first launch shows the **firewall prompt** for `mediad.exe`: allow it on **private
networks** (your home Wi-Fi). Without it, the phone cannot find or reach DVL. To change it later:
*Windows Security*, *Firewall & network protection*, *Allow an app through firewall*, `mediad`. On
Linux, a firewall (`ufw`) is off by default on Ubuntu; if you turned it on, allow port 8000/tcp and
mDNS (5353/udp) on your home network.

The phone can only connect while DVL is open on the PC.

The posters and the film information come on their own once you have added a source, with nothing
to set: see [posters and film information](film-information.md).

## The remote control (Android)

1. Copy the APK to the phone (USB cable, or download it on the phone) and open it.
2. Android asks to allow installing apps from this source (« unknown sources »): allow it for the app
   that opens the file (Files, Chrome...), then go back and choose *Install*.
3. Open the app: it looks for DVL on the Wi-Fi network. The phone must be on the same network as the
   PC. Choose the PC, then type the pairing code that DVL shows (*Settings*, *Devices and remote*, *Pair a phone*).

To install a newer APK, uninstall the old one first: two builds are not signed with the same key yet
(see [packages](../ci/packaging.md#known-limits)).

## Where the data is stored

| What | Where |
|---|---|
| Library, profiles, playback positions, paired phones | `mediad.db` in the data folder: `C:\Users\<you>\.mediad\` on Windows, `~/.mediad/` on Linux |
| Cached posters and pictures | `cache/images/` in the same folder |
| The app itself | `C:\Program Files\DVL\` (or your user folder) on Windows, `/opt/dvl/` on Linux |

Your media files stay where they are: DVL only reads them. Uninstalling DVL leaves the data folder,
so a reinstall keeps your library and paired phones. To remove everything, delete the `.mediad`
folder after uninstalling.
