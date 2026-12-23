# Mobile app: latency benchmark

Part of the [mobile app documentation](README.md).

Measures the phone -> daemon -> player latency against the 200 ms target of
`docs/adr/0002-daemon-clients-architecture.md`.

## How it works

`lib/dev/latency_screen.dart`, a hidden developer screen: a build made with
`--dart-define=DVL_DEV_TOOLS=true` shows a "Latency benchmark" button in Settings (the gear of the
remote's status line). A normal build does not show it. It is kept, hidden, rather than removed:
the release-build run named in the result below still needs it.
Everything is timed on the phone clock only. For each of 50 runs:

1. `GET /player` gives the current state; the target is the opposite of `state.playing`.
2. A `Stopwatch` starts, then the phone sends `POST /player/pause` or `/player/resume`.
3. The phone polls `GET /player` every 10 ms until `state.playing` equals the target.
4. The latency is the elapsed time. After 2 s without the target state, the run is a failure.

The screen shows the progress, then the median, the 95th percentile (nearest rank), the minimum,
the maximum, the failures and a verdict: within the target when the p95 is at most 200 ms and no
run failed. "Copy results" puts a plain-text block (all samples in ms) on the clipboard for the report.

The maths (`LatencyStats`, `latencyReport`) are pure Dart in `lib/dev/latency_stats.dart`. The calls
go through the `DaemonSession`, so tests use a fake daemon with a player that follows the commands.

## Run it

Run the app with `flutter run --release --dart-define=DVL_DEV_TOOLS=true`, pair the phone, make
sure the desktop app is running (it is the player), open a media item, then open Settings, tap
"Latency benchmark" and "Start". Without a connected player (409) or with a revoked token the
benchmark stops with a message. A network error during a run counts as a failure.

Tests: `test/latency_stats_test.dart` (maths, report), `test/latency_screen_test.dart` (screen).

## Result (2026-10-26)

Setup: Samsung Galaxy S8 (Android 8.0, debug build) on home Wi-Fi, desktop app and daemon on a
Windows 11 PC on the same network, 1080p H.264 video streamed from a local WebDAV source.

| Runs | Failures | Median | p95 (nearest rank) | Min | Max |
|---|---|---|---|---|---|
| 50 | 0 | 190.4 ms | 251.7 ms | 125.6 ms | 338.8 ms |

Against the 200 ms target of ADR 0002: the **median is just under it, the p95 is above it**
(with the median at 190 ms, a large share of the commands take longer than 200 ms). The target is
not met at p95.

These figures are an upper bound (see below): they include one `GET /player` round trip on top of
the command, and both apps ran in debug mode. A release-build run, and a split of the time between
Wi-Fi, daemon and player, are the next steps before deciding whether the architecture needs a
change (for example a WebSocket from the phone instead of HTTP calls).

## Result (2026-12-15)

Setup: Samsung Galaxy S8 (Android 8.0), **release build**, on home Wi-Fi; desktop app and daemon
on a Windows 11 PC on the same network, a 10-minute test video played from a local folder.

| Runs | Failures | Median | p95 (nearest rank) | Min | Max |
|---|---|---|---|---|---|
| 50 | 0 | 126.2 ms | 310.3 ms | 105.7 ms | 386.4 ms |

Run again on 2026-12-16, same setup, three series of 50 without touching the phone during a run
(the first series may have been disturbed by a touch):

| Series | Failures | Median | p95 | Min | Max |
|---|---|---|---|---|---|
| 1 | 0 | 123.6 ms | 282.3 ms | 109.5 ms | 318.6 ms |
| 2 | 0 | 120.6 ms | 297.3 ms | 108.3 ms | 589.4 ms |
| 3 | 0 | 120.3 ms | 209.9 ms | 105.3 ms | 383.2 ms |

The release build brings the median from 190 ms down to about 120 ms, **under the target**, but the
**p95 stays above 200 ms** (210 to 310 ms over the four series): about one command in twenty is
slow, as on 2026-10-26.
The daemon and player shares were measured on 2026-12-23, below. The pad keys (`POST /remote/key`) were
not timed on their own.

## Split between the daemon and the player (2026-12-23)

Setup: Android **emulator** on the Windows 11 PC that also runs the daemon and the desktop app
(release builds), so there is **no Wi-Fi** in the path; a 4-minute 1080p film from a local folder.
The daemon was run by a temporary launcher that timed each pause or resume from the moment it sends
the command to the player until it has the player's report.

| Series | Phone: median / p95 | Daemon to player and back: median / p95 |
|---|---|---|
| 1 | 16.9 / 20.5 ms | 1.0 / 3.6 ms |
| 2 | 16.5 / 23.2 ms | 0.9 / 1.8 ms |
| 3 | 16.2 / 20.2 ms | 1.0 / 3.5 ms |

The daemon and the player take a few milliseconds, so the slow commands measured on the Galaxy S8 are
not spent there. The likely cause is the Wi-Fi link or the phone itself, but this run does not show it:
it has neither.

## Known limits

- shortcut: the number is an **upper bound**. It includes up to one polling interval (10 ms) and
  the round trip of the `GET /player` that sees the change, on top of the command itself.
- It measures when the daemon reports the new state, not the moment the picture or sound changes.
- The state is reported by the player after it applies the command, so a slow player counts too.
- Wi-Fi jitter varies between runs: read the p95, not only the median.
