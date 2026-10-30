# S0 POC report

Decision of **2026-10-27**: the stack of [ADR 0001](adr/0001-stack.md) (Flutter, `media_kit`, Python
daemon) and the architecture of [ADR 0002](adr/0002-daemon-clients-architecture.md) are **kept**. No switch
criterion has failed, so the desktop client is not replaced by Qt/QML + libmpv. The reasons for Flutter are the
experience the group already has with it and the mobile app being Flutter too (see ADR 0001).

## Switch criteria

| # | Criterion | Result | Evidence |
|---|---|---|---|
| 1 | `media_kit` plays a 4K video full screen with an OSD | **Passed, with reservations** | [playback-measurements.md](desktop/playback-measurements.md) |
| 2 | Orca or NVDA announces the focus in a list | **Passed, with reservations** | [screen-reader-check.md](desktop/screen-reader-check.md) |
| 3 | The desktop client starts the daemon and plays | **Passed** | [daemon-connection.md](desktop/daemon-connection.md), whole app run on Linux |

Criterion 2: NVDA 2026.3 on Windows and Orca 51.1 on Linux (Wayland) announce the focused movie, the library
buttons and the player buttons. The check found two defects, fixed before the result: the focus of a tile was not
exposed, and the player buttons were named only by a tooltip, which NVDA does not read. Reservations: NVDA must
be started before the app, the pairing code announcement was not rechecked with NVDA, Orca adds "grayed" after a
selected tile, and only one Linux desktop was tested (no GNOME, KDE or X11).

Criterion 1: Tears of Steel 4K (3840x1714, 24 fps) plays full screen under the overlay on Windows 11 and
Arch Linux (Wayland). Reservations: on Linux, `media_kit_video` 2.0.1 draws the video on the CPU (about
100 % of a core); the app pins an unmerged pull request (media-kit#1466) to get GPU rendering (12 to 27 %
of a core). On Windows the frames are copied back from the GPU (`d3d11va-copy`, 42 % of a core). One
dropped frame per run, at the start. Not tested: another Linux machine, NVIDIA or AMD on Linux.

## Questions of ADR 0002

| Item | Result | Evidence |
|---|---|---|
| Daemon started and stopped by the desktop app | Passed (Windows, Linux) | [daemon-connection.md](desktop/daemon-connection.md) |
| `Range` streaming allows seeking | Passed: 18 seeks in a 1.4 GiB file, median 0.61 s, max 0.72 s (loopback, best case) | [seek-measurements.md](desktop/seek-measurements.md) |
| Phone to player under 200 ms | **Not met at p95**: median 190.4 ms, p95 251.7 ms, max 338.8 ms, 0 failures in 50 runs | [latency-benchmark.md](mobile/latency-benchmark.md) |
| Daemon packaged on both OS | Passed: PyInstaller, about 20 MB, Windows 11 and Ubuntu 24.04 (WSL); macOS not checked | [daemon/README.md](https://github.com/comelemasnedechermont/EPIKODI-DVL/blob/dev/daemon/README.md) |
| Mobile app discovers the daemon over mDNS | Passed on a real phone | [discovery-and-pairing.md](mobile/discovery-and-pairing.md) |

The latency figure is an upper bound (debug builds, one extra `GET /player` round trip included).

## Inconsistencies fixed in the ADRs

- **Scoring table** (ADR 0001): weights and totals added. Qt scores 64, Flutter 60: the table does not
  pick Flutter by itself: the choice rests on the group's existing Flutter experience, the mobile app being
  Flutter too, and development cost. This is now written.
- **SMB** (ADR 0001): the weakness is on the Python daemon, not on the Dart side, since only the daemon
  reads the shares.
- **Token and daemon reuse** (ADR 0002): standard input was never implemented; a reused daemon keeps
  its own token. Both now point to ADR 0004.
- **Rule 7** (ADR 0002): without a player, commands answer `409`; "browse the library" is limited to the
  routes that exist.
- **Navigation commands** (ADR 0002): the phone must also drive the 10-foot interface; these commands
  were missing from rule 2 and are listed as still to define.

## Open items

- Accessibility: check NVDA started after the app, Narrator, JAWS and other Linux desktops; the WCAG audit comes later.
- Latency: measure a release build and a WebSocket from the phone before changing the architecture.
- Remove the `media_kit_video` override once a release contains media-kit#1466.
