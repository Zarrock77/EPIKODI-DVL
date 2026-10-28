# Mobile app: latency benchmark

Part of the [mobile app documentation](README.md).

Measures the phone -> daemon -> player latency against the 200 ms target of
`docs/adr/0002-daemon-clients-architecture.md`.

## How it works

`lib/latency_page.dart`, reached from the "Latency benchmark" button of the paired daemon page.
Everything is timed on the phone clock only. For each of 50 runs:

1. `GET /player` gives the current state; the target is the opposite of `state.playing`.
2. A `Stopwatch` starts, then the phone sends `POST /player/pause` or `/player/resume`.
3. The phone polls `GET /player` every 10 ms until `state.playing` equals the target.
4. The latency is the elapsed time. After 2 s without the target state, the run is a failure.

The screen shows the progress, then the median, the 95th percentile (nearest rank), the minimum,
the maximum, the failures and a verdict: within the target when the p95 is at most 200 ms and no
run failed. "Copy results" puts a plain-text block (all samples in ms) on the clipboard for the report.

The maths (`LatencyStats`, `latencyReport`) are pure Dart in `lib/latency_stats.dart`. The calls
(`setPlaying`, `isPlaying`) are on `PairingClient`, so tests use `FakeClient`.

## Run it

Pair the phone, make sure the desktop app is running (it is the player), open a media item, then
tap "Latency benchmark" and "Start". Without a connected player (409) or with a revoked token the
benchmark stops with a message. A network error during a run counts as a failure.

Tests: `test/latency_stats_test.dart` (maths, report), `test/latency_page_test.dart` (screen).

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

## Known limits

- shortcut: the number is an **upper bound**. It includes up to one polling interval (10 ms) and
  the round trip of the `GET /player` that sees the change, on top of the command itself.
- It measures when the daemon reports the new state, not the moment the picture or sound changes.
- The state is reported by the player after it applies the command, so a slow player counts too.
- Wi-Fi jitter varies between runs: read the p95, not only the median.
