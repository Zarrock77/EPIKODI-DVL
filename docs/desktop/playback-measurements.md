# Desktop app: 4K playback measurements

Part of the [desktop app documentation](README.md).

Question: can `media_kit` (libmpv) play a 4K video full screen under the app's overlay, with hardware
decoding, at a CPU cost that fits a living-room PC?

Answer: yes on both OS. On Linux only with a patched `media_kit_video` (see [the rendering fix](#linux-rendering-fix)):
with the released 2.0.1 the video is drawn by the CPU and one core is saturated. On Windows the video is
drawn on the GPU, but decoded frames are copied back to memory (`d3d11va-copy`), which costs more CPU
than on Linux.

## How it is measured

`apps/desktop/tool/playback_bench.dart` opens a local file in a `Player`, shows it with the same layout
as `PlayerPage` (the `Video` widget, then `PlayerOverlay` at the bottom), and switches the window to full
screen. It prints:

- `media_kit: VideoOutput: ...`: whether the video is drawn on the GPU (`H/W rendering`) or by the CPU
  (`S/W rendering`), printed by the plugin itself;
- `[mpv/vd] Using hardware decoding (...)` and `[bench] WxH hwdec-current=...`: the decoder libmpv uses
  (`vaapi`, `nvdec`, `d3d11va`... is hardware decoding, `no` is software decoding).

CPU and RAM are read from outside the app, in a release build, after 15 s of playback, once per second
for 30 s. The CPU is the share of one core (100 % = one core busy), computed from `/proc/<pid>/stat`
(`utime + stime`); `ps -o %cpu` is not used because it averages since the start of the process.

## Results

### Linux

Machine: Intel Core i7-1255U (12 threads), Intel Iris Xe (ADL GT2), 15 GB RAM, Arch Linux (Omarchy),
Hyprland (Wayland), Mesa 26.2.5, mpv 0.41, Flutter 3.47.7.

File: Tears of Steel 4K (`tearsofsteel_4k.mov`, H.264, 3840x1714, 24 fps, 6.3 GB).

| `media_kit_video` | Session | Video drawn by | `hwdec-current` | CPU (avg) | RAM (avg) |
|---|---|---|---|---|---|
| 2.0.1 (pub.dev) | Wayland | CPU (`S/W rendering`) | `vaapi-copy` | 102 % | 477 MB |
| 2.0.1 (pub.dev) | XWayland | CPU (`S/W rendering`) | `vaapi-copy` | 87 % | 456 MB |
| fork `5c533691` (this branch) | Wayland | GPU | `vaapi` | 27 % | 374 MB |
| fork `5c533691` (this branch) | XWayland | GPU | `vaapi` | 12 % | 350 MB |
| plain `mpv --hwdec=auto-safe --fs` (reference) | Wayland | GPU | `vaapi` | 4 % | 265 MB |

The rows with 2.0.1 were measured with an earlier standalone version of the bench (same player, a
simpler overlay); the rows with the fork were measured with `tool/playback_bench.dart`. A screenshot
taken during playback shows the video full screen with the overlay on top.

### Windows

Machine: AMD Ryzen 5 7600X (6 cores, 12 threads), 31 GB RAM, NVIDIA GeForce RTX 2060 SUPER and the
Radeon graphics of the CPU, Windows 11 Pro. Same file, `tool/playback_bench.dart` in a release build
with the override (it only changes Linux code), 30 s after 15 s of playback.

| Video drawn by | `hwdec-current` | CPU (avg / max) | Working set (avg) | Private memory (avg) | GPU video decode engine |
|---|---|---|---|---|---|
| GPU (`Using H/W rendering`, ANGLE, Direct3D 11) | `d3d11va-copy` | 61 % / 106 % | 390 MB | 737 MB | 18 % |

CPU is the share of one core from `TotalProcessorTime`, memory from `Get-Process`, the decode engine
from the `\GPU Engine(pid_<pid>_*engtype_VideoDecode)\Utilization Percentage` counter (all adapters
summed). Which GPU decoded the video, and why libmpv picked the copy mode instead of `d3d11va`, were not
checked. The CPU is about twice the Linux figure; it stays under one core of a 12-thread CPU.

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
[#1346](https://github.com/media-kit/media-kit/pull/1346). The pull request only changes files under
`media_kit_video/linux/`; the Windows build was checked with the override.

Changing nothing else does not help: `GDK_BACKEND=x11`, `media_kit` from its `main` branch and
`hwdec=vaapi` all keep the software rendering.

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
PID=$(pgrep -f salon_desktop); T=$(getconf CLK_TCK)
prev=$(awk '{print $14+$15}' /proc/$PID/stat); sleep 1
for i in $(seq 30); do cur=$(awk '{print $14+$15}' /proc/$PID/stat)
  echo "cpu=$(( (cur-prev)*100/T ))% rss=$(awk '/VmRSS/{print int($2/1024)}' /proc/$PID/status)MB"
  prev=$cur; sleep 1; done
```

On Windows, from PowerShell while the video plays (100 = one core):

```powershell
$p = Get-Process salon_desktop; $prev = $p.TotalProcessorTime.TotalMilliseconds
1..30 | ForEach-Object { Start-Sleep 1; $p.Refresh(); $cur = $p.TotalProcessorTime.TotalMilliseconds
  "cpu={0:N0}% ws={1:N0}MB" -f (($cur - $prev) / 10), ($p.WorkingSet64 / 1MB); $prev = $cur }
```

The Task Manager (Details tab, and the "Video Decode" graph of the GPU in the Performance tab) gives the
same figures by eye. The bench's `print` output reaches a redirected stdout
(`Start-Process ... -RedirectStandardOutput`) in a release build.

## Not measured

- Dropped frames: the frames shown on screen were not counted, on either OS.
- On Windows: no screenshot taken during the measured run, and `d3d11va` without copy was not tried.
- Another Linux machine (X11 desktop, NVIDIA or AMD GPU).
