# Desktop app: grid measurements

Part of the [desktop app documentation](README.md). User story #115, task #290; measured again with the
poster images for user story #442, task #443.

Question: does the poster grid ([library](library-and-player.md)) scroll without a visible stutter
through a thousand movies when an arrow key is held, and does its memory stay bounded?

Answer: yes, once two things were fixed. With a key held through 1000 movies and back, twice, the
grid now follows the 144 Hz screen of the test machine: 140 frames per second, 99 % of the frames
less than 14.8 ms after the previous one, and the memory comes back to the same level after each
trip. Before, it fell to 55 frames per second with frequent stutters, and up to one press in two
was lost after the first trip.

With the poster images it stays smooth: 129 frames per second, and no stutter over 33.3 ms while the
grid moves ([with the images](#with-the-poster-images)).

**Target**: 60 frames per second, the rate of a TV, so a frame at most 16.7 ms after the previous
one; a gap over 33.3 ms (two frames missed at 60 Hz) is a stutter that can be seen.

## How it is measured

`apps/desktop/tool/grid_bench.dart`, run by hand in profile mode, full screen:

- The Movies section (`LibrarySection` and its `PosterGrid`) in the frame of the app shell (the
  content area of the 1920 × 1080 canvas), fed by an in-memory client of 1000 movies: no daemon, no
  file, the pages of 50 answered at once.
- The focus goes down to the last row, back up to the first, twice, through the same action as a key
  press, 30 times a second: the repeat rate of a held key with the default setting of Windows.
- Printed: the presses per trip, the pages asked, the frame timings of Flutter (`FrameTiming`) for
  the whole run, and the resident memory of the process at each end of each trip.
- **Gap between frames**: the time between two frames on screen (end of their raster). That is
  what the eye sees; the raster time alone includes the wait for the screen on this machine.
- A window started from a terminal often does not get the system focus, or loses it during the run:
  Flutter then marks the app inactive and suspends its focus. The bench gives the focus back to the
  poster focused last and counts it (`focus given back ... times`); the window keeps drawing.
- **Posters**: each movie has an image at a URL of its own, asked over HTTP to a server in another
  isolate of the app, so each one is fetched, decoded and kept apart. The pictures are 185 × 278, the
  size of the thumbnails of the daemon, as PNG files of 29 KB on average.
  `--dart-define=IMAGES=false` leaves them out: the gradient, the type icon, the veil and the title
  ([library](library-and-player.md#a-poster)).
- **Pauses**: the bench presses nothing for 0.3 s at the end of each trip, so the longest gaps are
  there. It prints when each gap over 33.3 ms happened and when each trip ended, to tell them apart.

## Results without images

Machine: Windows 10 Home 22H2, AMD Ryzen 7 5800X (8 cores), 32 GB RAM, NVIDIA GeForce GTX 1080 Ti,
screen 1920 × 1080 at 144 Hz, pixel ratio 1. Flutter 3.47.8, profile build, renderer Impeller on
OpenGL ES (the default of the Windows app). 7 columns, 143 rows; 20 pages asked, each once.

Each line is one run of two round trips (four trips of 142 rows).

| Version of the grid | Presses per trip | Frames per second | Gaps over 16.7 ms | Gaps over 33.3 ms | Gap, 90 % / 99 % (ms) | Raster, average (ms) | Memory, start → end (peak), MB |
|---|---|---|---|---|---|---|---|
| Before: as merged by #286 | 142, 241, 304, 241 | 54.6 | 828 of 1 799 | 130 | 32.5 / 36.9 | 18.2 | 178 → 233 (240) |
| A press always moves (fix 1) | 142, 142, 142, 142 | 72.0 | 367 of 1 483 | 56 | 29.5 / 36.2 | 13.6 | 179 → 225 (235) |
| Gradients drawn from images (fix 2) | 142, 142, 142, 142 | **140.3** | **13** of 2 891 | **3** | **11.7 / 14.8** | **3.7** | 128 → 142 (148) |

The construction of a frame (`build`) stayed under 1 ms on average in every run: moving the focus
rebuilds the two posters concerned, not the grid. The image cache stayed empty (no image yet).

### Fix 1: a held key lost presses

The grid kept one focus node per poster, and checked `node.context != null` to know whether the
poster of the next row was built. A node keeps the context of a poster scrolled out of the grid, so
on the way back the grid asked the focus of a node no longer in the tree: nothing happened, and the
next press started again from the same poster. On the way down, the nodes were new, so it worked
(142 presses for 142 rows), which hid the defect. And while the focus of a poster not built yet was
on its way (one frame later), the next press also started from the old poster.

Now the grid checks `context.mounted`, and remembers the poster it sent the focus to: each press
moves one poster, even before the previous focus landed. Two widget tests cover it
(`library_section_test.dart`).

### Fix 2: the gradients took most of each frame

Comparison runs, with the fix 1, changing only what a poster draws:

| What each poster draws | Frames per second | Raster, average (ms) |
|---|---|---|
| A plain rounded box (nothing else) | 135.8 | 0.4 |
| Everything, without a repaint boundary per poster | 72.3 | 13.3 |
| Everything, without the clip of the rounded corners | 71.4 | 13.6 |
| Everything but the icon and the title | 74.2 | 13.1 |
| Everything but the two gradients (a plain colour, no veil) | 137.9 | 0.8 |
| The gradients drawn once into images, each image filling the rounded shape as a shader | 74.1 | 13.3 |
| The gradients drawn once into images, each image drawn as a rectangle inside a rounded clip | **140.3** | **3.7** |

The cost is filling a shape with a shader (the two gradients of each poster, the background and the
veil under the title), about 28 posters on screen: with Impeller on OpenGL ES that took about 13 ms a
frame, whether the shader is a gradient or an image. Neither the clip, the repaint boundaries, the
text nor the icon matter.
Each gradient is now drawn once into an image (`_Gradient` in `lib/poster_grid.dart`), and each
poster draws that image as a textured rectangle inside its rounded corners: same picture,
a tenth of the cost.

### What did not show up

- The pages: 50 movies per page, each asked once, as their posters are built; 20 pages for the
  whole grid.
- The memory: no growth from one trip to the next. The 1000 focus nodes and items are kept, but are
  small; the rest is the renderer.

## With the poster images

Measured on 2026-12-14 on the same machine, now with a 2560 × 1440 screen at 144 Hz: 10 columns, 100
rows. The two versions were run on that screen, so the lines compare with each other, not with the
table above. Each line gives the range of the complete runs (three without images, six with them); a
run that a loss of the system focus cut short is left out.

| Posters | Frames per second | Gaps over 16.7 ms | Gaps over 33.3 ms while the grid moves | Gap, 90 % / 99 % (ms) | Raster, average (ms) | Memory, start → end (peak), MB |
|---|---|---|---|---|---|---|
| Without images | 140.1 to 140.4 | 3 of about 2 050 | 0 | 8.2 to 8.4 / 11.5 to 11.7 | 2.3 to 2.5 | 133 to 135 → 142 to 150 (159) |
| With images | 128.3 to 129.3 | 46 to 60 of about 1 960 | **0** | 9.2 to 9.5 / 21.1 to 24.4 | 3.5 to 3.7 | 155 to 167 → 184 to 202 (216) |

- The images cost about 11 frames per second on a 144 Hz screen. Half of the frames still come 7 ms
  after the previous one; the slowest 1 % come 21 to 24 ms after it: one frame missed at 60 Hz.
- Every gap over 33.3 ms (3 without images, 4 with them) is in a pause of the bench, after the last
  press of a trip.
- **Memory**: bounded. The image cache of Flutter fills to its limit, 100 MB, which is 564 posters at
  this size, and drops the oldest ones; the memory does not grow from one trip to the next.

Not measured: JPEG files, as TMDB gives them, instead of PNG; the real daemon, which reads each image
from the disk; and Linux.

## Reproduce

From `apps/desktop/` (Windows; the window opens full screen and closes by itself at the end):

```bash
flutter run --profile -d windows -t tool/grid_bench.dart
# options: --dart-define=ITEMS=1000 (movies), --dart-define=RATE=30 (presses per second),
#          --dart-define=IMAGES=false (no poster images)
```

Read the `[grid]` lines. On Linux, the same command with `-d linux`; not run yet (no Linux machine
with a screen was available).
