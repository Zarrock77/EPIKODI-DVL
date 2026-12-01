# Desktop app: grid measurements

Part of the [desktop app documentation](README.md). User story #115, task #290.

Question: does the poster grid ([library](library-and-player.md)) scroll without a visible stutter
through a thousand movies when an arrow key is held, and does its memory stay bounded?

Answer: yes, once two things were fixed. With a key held through 1000 movies and back, twice, the
grid now follows the 144 Hz screen of the test machine: 140 frames per second, 99 % of the frames
less than 14.8 ms after the previous one, and the memory comes back to the same level after each
trip. Before, it fell to 55 frames per second with frequent stutters, and up to one press in two
was lost after the first trip.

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
- The posters have no image yet (#279): each one is a gradient, the type icon, the veil and the
  title ([library](library-and-player.md#a-poster)).

## Results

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
- Posters decoded at their display size, and a bounded image cache: there is no image yet. To check
  again when the posters come from the daemon (#279): decode them at the size of the grid
  (`cacheWidth`), and run this bench again.

## Reproduce

From `apps/desktop/` (Windows; the window opens full screen and closes by itself at the end):

```bash
flutter run --profile -d windows -t tool/grid_bench.dart
# options: --dart-define=ITEMS=1000 (movies), --dart-define=RATE=30 (presses per second)
```

Read the `[grid]` lines. On Linux, the same command with `-d linux`; not run yet (no Linux machine
with a screen was available).
