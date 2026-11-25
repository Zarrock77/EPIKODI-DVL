# Desktop app: MP4, MKV and WebM playback

Part of the [desktop app documentation](README.md).

Question: does the app play MP4, MKV and WebM files through the daemon's stream route, with the
steps a user takes (start, seek forward and back, pause and resume, end of the file), on Windows and
on Linux?

Answer on Windows: yes for the four files checked, MKV with two audio tracks and eight subtitle
tracks included. H.264 is decoded by the GPU, VP8 (WebM) in software. The check found one defect in
our code, fixed (see [below](#defect-found-and-fixed)). **Linux is not checked yet.**

## How it is checked

`apps/desktop/tool/format_check.dart` plays each file in a media_kit `Player` shown by a `Video`
widget, as the app does, through the stream route of a running daemon (`HttpDaemonClient.streamUrl`
with the local token). The sound is muted (decoded and sent to the audio output, not heard), unless
`--dart-define=SOUND=true`, which plays it at full volume to listen to it. For each file it:

1. starts it: ok once 0.5 s has played (the time printed includes those 0.5 s);
2. seeks forward, then back, by the overlay's step (10 s): ok once 0.5 s has played past the target
   without buffering, the rule of `seek_bench.dart` ([seek-measurements.md](seek-measurements.md));
3. pauses: ok if the position holds for 1.5 s; resumes: ok once 0.5 s more has played;
4. seeks to 3 s before the end: ok once libmpv reports the end (`completed`).

It also records what libmpv found (container, video and audio codecs, size, the number of audio and
subtitle tracks), the hardware decoder in use (`hwdec-current`, `no` for software), the audio output
libmpv opened with the rate and channels it sends there (`current-ao`, `audio-out-params`), mpv's
dropped frame counters, and every error libmpv reported, sorted by the app's rule ([`cannotOpen`](library-and-player.md#playback-errors-and-the-end-of-a-media)):
« stops the app » for an error the app would show as a failure, « recovered » for the others. A
failed step, or an error that stops the app, makes it exit with 1.

### Run it

1. Install the reduced demo library: from `daemon/`, `uv run python scripts/install_demo_library.py --reduced`.
2. Start the daemon with a known token, and add `daemon/media-demo` as a local source (from the app,
   or `POST /sources`); note its id.
3. From `apps/desktop/`, build and run the tool with the token, the source id and the paths, as a scan
   returns them, separated by `|`:

```
flutter build windows --debug -t tool/format_check.dart --dart-define=MEDIAD_LOCAL_TOKEN=<token> --dart-define=SOURCE_ID=<id> "--dart-define=MEDIA_PATHS=/Films/Wing It! (2023).mp4|/Series/Caminandes/Saison 1/Caminandes - Épisode 1 - Llama Drama.mp4|/Films/test5.mkv|/Series/Caminandes/Saison 1/03 - Llamigos.webm"
build\windows\x64\runner\Debug\salon_desktop.exe
```

On Linux, `flutter build linux` and `build/linux/x64/debug/bundle/salon_desktop`. In Git Bash on
Windows, set `MSYS_NO_PATHCONV=1` first: otherwise Git Bash turns the first `/Films/...` into a
Windows path. The build replaces the app in the build folder: build the app again afterwards.

## Results

Windows 10 (build 19045), debug build, 2026-11-25, files of the reduced demo library (codecs and
tracks as listed in `daemon/scripts/demo_library.toml`), at full volume (`SOUND=true`). A first run,
muted, gave the same results within 50 ms. libmpv names the WebM container `mkv`: WebM is a subset
of Matroska.

| File | Container | Video | Audio | Size | Audio / subtitle tracks | Decoding | Audio output | Start | Seek +10 s | Seek -10 s | Pause and resume | End | Dropped frames | Errors |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| `Wing It! (2023).mp4` | MP4 | H.264 | AAC | 1280x720 | 1 / 0 | GPU (`d3d11va-copy`) | WASAPI, 44.1 kHz stereo | ok, 923 ms | ok, 564 ms | ok, 563 ms | ok | ok | 0 | none |
| `Caminandes - Épisode 1 - Llama Drama.mp4` | MP4 | H.264 | AAC | 1920x1080 | 1 / 0 | GPU (`d3d11va-copy`) | WASAPI, 44.1 kHz stereo | ok, 874 ms | ok, 565 ms | ok, 617 ms | ok | ok | 0 | none |
| `test5.mkv` | MKV | H.264 | AAC | 1024x576 | 2 / 8 | GPU (`d3d11va-copy`) | WASAPI, 44.1 kHz stereo | ok, 924 ms | ok, 565 ms | ok, 565 ms | ok | ok | 0 | none |
| `03 - Llamigos.webm` | WebM | VP8 | Opus | 1920x1080 | 1 / 0 | software | WASAPI, 44.1 kHz stereo | ok, 1028 ms | ok, 567 ms | ok, 565 ms | ok | ok | 0 | « Could not open codec. », recovered |

Every file reached the Windows audio output (WASAPI); libmpv converts each to the rate of the
device, 44.1 kHz here (Opus is decoded at 48 kHz).

The accented name (`Épisode`) checks the URL encoding of the stream route. Linux: not checked yet,
to run with the same command on a Linux machine.

## Defect found and fixed

On Windows, libmpv tries the hardware decoders (CUDA, then Intel Quick Sync) before decoding VP8 in
software, and logs « Could not open codec. » on the way. The first version of the playback error
(#293) treated any error before the media played as a media that cannot be opened, so **the WebM
file showed « This media cannot be played »**. A throwaway build showed that this error comes once
libmpv has opened the file (its duration is known), while every failure measured for #293 comes
before. `cannotOpen` (`lib/playback_failure.dart`) now holds that rule, shared by `PlayerPage` and
this check.

## Not checked

- Linux.
- What the speakers play: the check shows the sound reaches the audio output, a person listens to
  it (`SOUND=true`). The picture: the check reads libmpv's state, not the screen. The app's own page:
  the check uses the same `Player` and `Video`, not `PlayerPage`.
- The second audio track of `test5.mkv`: only the default one plays (choosing a track is #122).
- Other codecs: VP9, HEVC, AV1, AC-3 5.1 (the full demo library has VP9 and AC-3, see
  [media.md](../demo-library/media.md)).
