# Desktop app: seek measurements

Part of the [desktop app documentation](README.md).

Question: can `media_kit` (libmpv) seek forward and backward in a file of at least 1 GB served by the
daemon streaming route ([streaming.md](../daemon/streaming.md)), and how long does playback take to resume?

Answer: yes. Every seek was answered by a new `Range` request and playback resumed in 0.57 to 0.72 s
(target + 0.5 s of playback included), on loopback.

## How it is measured

`apps/desktop/tool/seek_bench.dart` opens the stream URL built by `HttpDaemonClient` (with its Bearer
header) in a `Player` shown by a `Video` widget, waits for 3 s of playback, then seeks to 10 %, 90 %,
50 %, 5 % of the duration, then +30 s and -30 s from the current position. After each seek it waits 3 s.

- The clock starts when `seek()` is called. It stops at the first position update between
  *target + 0.5 s* and *target + 10 s* received while the player is not buffering. mpv publishes the
  target as the position as soon as the seek starts, so the 0.5 s of media played after the target is
  what proves that frames really flow again. **Subtract 0.5 s for the seek itself** (about 70 to 220 ms).
- A seek that does not resume within 30 s is printed as `FAILED` and the exit code is 1.
- The `Video` widget is needed: without a video output libmpv reads the audio only, and a 1.5 GB file
  then fits entirely in its demuxer cache, so every seek is a cache hit and measures nothing. With
  it, the mpv log shows no `in-cache seek` and the daemon logs one extra `206` per seek.
- It is a debug build, on loopback, with the share on the same machine: this is the best case. A real
  NAS over Wi-Fi adds its own latency to every `Range` request.

## Results

Machine: Windows 11 Pro, AMD Ryzen 5 7600X (6 cores), 31 GB RAM, NVIDIA GeForce RTX 2060 SUPER
(hardware decoding `d3d11va`), daemon, WebDAV share and app on the same machine.

File: `Films/Seek.Bench.2020.mkv`, 1 510 473 009 bytes (1.41 GiB), 8 min, H.264 1920x1080 30 fps at
25 Mbit/s constant, one keyframe every 2 s, AAC audio, synthetic (`testsrc2`).

Three runs, resume time in ms (target + 0.5 s played):

| Seek | Position | Run 1 | Run 2 | Run 3 |
|---|---|---|---|---|
| 10 % (forward) | 0:00:48 | 629 | 631 | 618 |
| 90 % (forward) | 0:07:12 | 574 | 573 | 586 |
| 50 % (backward) | 0:04:00 | 568 | 567 | 567 |
| 5 % (backward) | 0:00:24 | 604 | 600 | 592 |
| +30 s | 0:00:57 | 723 | 714 | 676 |
| -30 s | 0:00:31 | 668 | 647 | 638 |
| **Median** | | 629 | 631 | 618 |
| **Max** | | 723 | 714 | 676 |

Over the 18 seeks: median 0.61 s, maximum 0.72 s. The short seeks (+30 s, -30 s) were the slowest in every run; the cause
was not investigated.

## Reproduce

From the repository root (Windows, Git Bash; `MSYS_NO_PATHCONV=1` keeps `/Films/...` from being
rewritten as a Windows path). The video is never committed (`media-demo/` and `*.mkv` are ignored).

```bash
# 1. A throwaway ffmpeg (not a dependency of the project) and the test video, 8 min at 25 Mbit/s
cd daemon
FF=$(uv run --with imageio-ffmpeg python -c "import imageio_ffmpeg;print(imageio_ffmpeg.get_ffmpeg_exe())" | tail -1)
mkdir -p media-demo/Films
"$FF" -f lavfi -i testsrc2=size=1920x1080:rate=30 -f lavfi -i sine=frequency=440:sample_rate=48000 -t 480 \
  -c:v libx264 -preset ultrafast -g 60 -keyint_min 60 -sc_threshold 0 -b:v 25M -minrate 25M -maxrate 25M \
  -bufsize 50M -x264-params nal-hrd=cbr -pix_fmt yuv420p -c:a aac -b:a 192k media-demo/Films/Seek.Bench.2020.mkv

# 2. The share (port 8081 if 8080 is taken) and the daemon, in two terminals
uv run python scripts/demo_webdav.py --port 8081
export MEDIAD_LOCAL_TOKEN=$(python -c "import secrets;print(secrets.token_hex(32))")
uv run python -m mediad

# 3. Register the share, note the "id" of the answer
curl -s -X POST localhost:8000/sources -H "Authorization: Bearer $MEDIAD_LOCAL_TOKEN" \
  -H 'Content-Type: application/json' -d '{"url":"http://127.0.0.1:8081/media"}'

# 4. The benchmark, from apps/desktop (the table is printed in the console, the app then exits)
cd ../apps/desktop
MSYS_NO_PATHCONV=1 flutter run -d windows -t tool/seek_bench.dart \
  --dart-define=MEDIAD_LOCAL_TOKEN=$MEDIAD_LOCAL_TOKEN --dart-define=SOURCE_ID=<id> \
  --dart-define=MEDIA_PATH=/Films/Seek.Bench.2020.mkv
```

`DAEMON_URL` (default `http://127.0.0.1:8000`) can also be defined. The `demo_webdav.py` script
creates empty placeholder files next to the video; they do not matter here.

## Known limits

- Loopback only, one machine, a synthetic file: see the note on a real network above. Not measured over
  Wi-Fi or against a real NAS.
- Constant bitrate and a keyframe every 2 s: a file with sparse keyframes seeks slower.
- Only Matroska / H.264 was measured.
