# Desktop app: 4K playback measurements

Part of the [desktop app documentation](README.md).

Question: can `media_kit` (libmpv) play a 4K video full screen under the app's overlay, with hardware
decoding, without visible stutter, at a CPU cost that fits a living-room PC?

Answer: yes on both OS. On Linux only with a patched `media_kit_video` (see [the rendering fix](#linux-rendering-fix)):
with the released 2.0.1 the video is drawn by the CPU and one core is saturated. On Windows the video is
drawn on the GPU, but decoded frames are copied back to memory (`d3d11va-copy`), which costs more CPU
than on Linux. mpv dropped one frame per run on both OS, at the start.

## How it is measured

`apps/desktop/tool/playback_bench.dart` opens a local file in a `Player`, shows it with the same layout
as `PlayerPage` (the `Video` widget, then `PlayerOverlay` at the bottom), and switches the window to full
screen. It prints:

- `media_kit: VideoOutput: ...`: whether the video is drawn on the GPU (`H/W rendering`) or by the CPU
  (`S/W rendering`), printed by the plugin itself;
- `[mpv/vd] Using hardware decoding (...)` and `[bench] WxH hwdec-current=...`: the decoder libmpv uses
  (`vaapi`, `nvdec`, `d3d11va`... is hardware decoding, `no` is software decoding);
- every 10 s, mpv's counters: `frame-drop-count` (frames the video output dropped because they were
  late), `decoder-frame-drop-count` and `vo-delayed-frame-count`.

`--dart-define=HWDEC=<value>` sets mpv's `--hwdec` (empty: media_kit's default, `auto` on desktop).

CPU and RAM are read from outside the app, in a release build, after 15 s of playback, once per second
for 30 s. The CPU is the share of one core (100 % = one core busy) over the real time between two
samples: from `/proc/<pid>/stat` (`utime + stime`) on Linux, from `TotalProcessorTime` on Windows.
`ps -o %cpu` is not used because it averages since the start of the process.

mpv's counters do not see what Flutter does with the frames. On Wayland, the frames the app window
really shows were also counted, from the `wl_surface.commit` requests of the window
(`WAYLAND_DEBUG=client`) and the time between two of them.

## Results

File: Tears of Steel 4K (`tearsofsteel_4k.mov`, H.264, 3840x1714, 24 fps, 6.3 GB).

### Linux

Machine: Intel Core i7-1255U (12 threads), Intel Iris Xe (ADL GT2), 15 GB RAM, 1920x1080 60 Hz
screen, Arch Linux (Omarchy), Hyprland (Wayland), Mesa 26.2.5, mpv 0.41, Flutter 3.47.7.

| `media_kit_video` | Session | Video drawn by | `hwdec-current` | CPU (avg) | RAM (avg) |
|---|---|---|---|---|---|
| 2.0.1 (pub.dev) | Wayland | CPU (`S/W rendering`) | `vaapi-copy` | 102 % | 477 MB |
| 2.0.1 (pub.dev) | XWayland | CPU (`S/W rendering`) | `vaapi-copy` | 87 % | 456 MB |
| fork `5c533691` (this branch) | Wayland | GPU | `vaapi` | 27 % | 383 MB |
| fork `5c533691` (this branch) | XWayland | GPU | `vaapi` | 12 % | 352 MB |
| plain `mpv --hwdec=auto-safe --fs` (reference) | Wayland | GPU | `vaapi` | 4 % | 265 MB |

The rows with 2.0.1 were measured with an earlier standalone version of the bench (same player, a
simpler overlay); the rows with the fork were measured with `tool/playback_bench.dart`. A screenshot
taken during playback shows the video full screen with the overlay on top.

Frames (fork, Wayland): mpv counted 1 dropped frame at the start of each run, then none, and no
decoder drop and no delayed frame over 70 s. The window committed 25.7 frames per second over 30 s
(the video has 24 fps, the overlay adds a few). The gaps between commits follow the cadence of 24 fps on
a 60 Hz screen (33 or 50 ms): 710 of the 761 gaps were between 20 and 55 ms, 50 were under 20 ms
(overlay updates) and **one** was 70 ms or more (96 ms): one late frame in 30 s, no visible stutter.

### Windows

Machine: AMD Ryzen 5 7600X (6 cores, 12 threads), 31 GB RAM, NVIDIA GeForce RTX 2060 SUPER (driver
32.0.16.1714) and the Radeon graphics of the CPU, 3440x1440 screen, Windows 11 Pro. Same file and bench,
release build with the override (it only changes Linux code), 30 s after 15 s of playback.

| `--hwdec` | Video drawn by | `hwdec-current` | CPU (avg / max) | Working set (avg) | Private memory (avg) | NVIDIA decoder |
|---|---|---|---|---|---|---|
| `auto` (default) | GPU (ANGLE, Direct3D 11) | `d3d11va-copy` | 42 % / 70 % | 387 MB | 732 MB | 6 % (10 % max) |
| `d3d11va` (forced) | GPU (ANGLE, Direct3D 11) | `no` (software decoding) | 59 % / 72 % | 593 MB | 914 MB | 0 % |

- The NVIDIA decoder is busy during playback (`nvidia-smi --query-gpu=utilization.decoder`), so the RTX
  2060 SUPER decodes the video.
- Why the copy mode: media_kit draws the video with OpenGL through ANGLE (`libmpv_render` loads the
  `d3d11-egl`, `dxva2-egl` and `d3d11va` interops). Forced to `d3d11va`, mpv tries `h264-d3d11va`
  and falls back to software decoding, so no zero-copy interop works with this output here and `auto`
  picks `d3d11va-copy`, the only hardware path left. Why the interop fails was not investigated.
- Frames: mpv counted 1 dropped frame at the start of each run, then none, and no decoder drop and no
  delayed frame over 70 s. The frames shown by the Windows compositor were not counted.
- A screenshot during playback shows the video full screen (pillarboxed on the ultrawide screen) with
  the overlay at the bottom.

### The whole app on Linux

The app itself (not the bench) was also run on the Linux machine above, on 2026-10-26, from
`apps/desktop` with a release build and no daemon running:

- it started the daemon itself (`uv run --directory ../../daemon python -m mediad`), which registered
  the player channel;
- the connect form (keyboard only) added the demo WebDAV source and the library showed the scan;
- Enter on Tears of Steel played it through the daemon stream route (`206` answers), drawn on the GPU,
  with the overlay; the daemon received the position (`GET /player`: `playing: true`); about 14 % of
  one core in a window (not full screen);
- "Pair a phone" showed a code and the daemon address; a phone paired with that code through
  `POST /pair` appeared in "Paired phones" (then revoked);
- closing the window stopped the app and the daemon (`uv` and its Python child).

Found on the way: the daemon skips `.mov` files (listed in [known-limits.md](known-limits.md)), and the
paired phones dialog showed the name and the id of a phone stuck together (`Test phone (Linux check)fdd10a40`),
fixed in this branch with a 12 px gap.

## Linux rendering fix

With `media_kit_video` 2.0.1 the log says `EGL display or context is invalid.` then `S/W rendering.`.
Since Flutter 3.38 the engine renders in its own EGL context on its own thread, so no EGL context is
current on the thread where plugins run. `linux/video_output.cc` of 2.0.1 calls `eglGetCurrentContext()`
there, finds none, and falls back to software rendering: libmpv copies every decoded frame back from the
GPU (`vaapi-copy`) and converts and scales it on one CPU thread. This is
[media-kit/media-kit#1404](https://github.com/media-kit/media-kit/issues/1404); it affects X11 and Wayland
and every GPU vendor according to the reports there.

[media-kit/media-kit#1466](https://github.com/media-kit/media-kit/pull/1466) (open, not merged as of
2026-10-26) creates the EGL display from GDK's native display when no context is current. `pubspec.yaml`
pins that pull request's commit through `dependency_overrides`, with a `shortcut:` note: remove the
override once a release of `media_kit_video` contains #1466 or the broader renderer rework
[#1346](https://github.com/media-kit/media-kit/pull/1346).

Changing nothing else does not help: `GDK_BACKEND=x11`, `media_kit` from its `main` branch and
`hwdec=vaapi` all keep the software rendering.

### What the override brings in

The pinned commit is the official `main` branch of media-kit as of 2026-08-30 (`c533e446`, merged by
its maintainers: the workspace migration, Swift Package Manager for Apple platforms, and a Linux fix
that stops blocking Flutter's raster thread, #1440) plus one commit, the pull request.

The pull request was read on 2026-10-26 (`linux/isolated_egl.cc`, `texture_gl.cc`, `video_output.cc`,
a test program). It only touches the Linux native code, calls EGL, OpenGL and GDK only, reads no input
from outside the process and adds no dependency. Every failure (no display, no config, no context,
an EGLImage that cannot be shared) is logged with its reason and falls back to the software rendering
of 2.0.1, so the worst case seen in review is today's behavior rather than a black picture. Points
noted, none blocking for this POC:

- texture names deleted later in Flutter's context wait in a list; names of a context that is gone
  are never removed from it (a few integers per disposed output);
- an EGL context current on the platform thread that is neither Flutter's nor GDK's would be taken for
  Flutter's (it does not happen with Flutter 3.47);
- its test program is run by hand, not by media-kit's CI.

Opening and closing the player (the app's back button, then closing the window) went through the
pull request's dispose path on Linux without error.

## Reproduce

The video is never committed. Download and unzip it (CC BY 3.0, Blender Foundation):
<https://download.blender.org/demo/movies/ToS/tearsofsteel_4k.mov.zip> (6.7 GB).

```bash
cd apps/desktop
flutter run -d linux --release -t tool/playback_bench.dart \
  --dart-define=MEDIA_FILE=$HOME/videos/tearsofsteel_4k.mov
# Windows: -d windows, and a short path if the build fails on MAX_PATH (see run-and-test.md)
```

CPU and RAM on Linux, from another terminal while the video plays:

```bash
PID=$(pgrep -f 'bundle/salon_desktop$'); T=$(getconf CLK_TCK)
prev=$(awk '{print $14+$15}' /proc/$PID/stat); sleep 1
for i in $(seq 30); do cur=$(awk '{print $14+$15}' /proc/$PID/stat)
  echo "cpu=$(( (cur-prev)*100/T ))% rss=$(awk '/VmRSS/{print int($2/1024)}' /proc/$PID/status)MB"
  prev=$cur; sleep 1; done
```

On Windows, from PowerShell while the video plays (100 = one core, over the real interval):

```powershell
$p = Get-Process salon_desktop; $clock = [Diagnostics.Stopwatch]::StartNew()
$prev = $p.TotalProcessorTime.TotalMilliseconds; $t = 0
1..30 | ForEach-Object { Start-Sleep 1; $p.Refresh(); $cur = $p.TotalProcessorTime.TotalMilliseconds
  $now = $clock.Elapsed.TotalMilliseconds
  "cpu={0:N0}% ws={1:N0}MB" -f (100 * ($cur - $prev) / ($now - $t)), ($p.WorkingSet64 / 1MB)
  $prev = $cur; $t = $now }
```

The bench's `print` output reaches a redirected stdout (`Start-Process ... -RedirectStandardOutput`) in
a release build on Windows.

Frames shown on Wayland: run the bench with `WAYLAND_DEBUG=client` (stderr to a file), then measure the
gaps between the `wl_surface#<n>.commit()` lines of the window.

## Not measured

- Another Linux machine: no X11 desktop, NVIDIA or AMD GPU (only the laptop above was reachable).
- The frames shown by the Windows compositor (only mpv's counters).
- Why the zero-copy `d3d11va` interop fails with media_kit's ANGLE output on Windows.
