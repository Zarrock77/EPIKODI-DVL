# Mobile app: the remote

Part of the [mobile app documentation](README.md). The layout is ui-spec
[section 9](../design/ui-spec.md#9-phone-remote). The phone never talks to the player: every press
is a call to the daemon, which passes it to the TV.

## The controls

The "Remote" tab (`lib/screens/remote_controls.dart`), on a page that scrolls:

| Button | TalkBack name | Call |
|---|---|---|
| Arrows of the pad | Up, Down, Left, Right | `POST /remote/key` |
| OK | OK | `POST /remote/key` |
| Back, Home | Back, Home | `POST /remote/key` |
| Play/Pause | Play or pause | `POST /remote/key` (`play_pause`) |
| Back 10 s, Forward 10 s | Back 10 seconds, Forward 10 seconds | `POST /player/seek`, delta of 10 s |
| Volume -, Volume + | Volume down, Volume up | `POST /player/volume`, delta of 5 |
| Subtitles, Audio | Subtitles, Audio | open a list (below) |

"Play/Pause" reads "Pause" or "Play" once the [player state](player-link.md) says what the TV does.

The 10 s and 5 are the steps of the TV (`seekStep` and `volumeStep` of the desktop player).

What each key does on the TV is in [keyboard navigation](../desktop/keyboard-navigation.md).

A held arrow repeats about 8 times per second (ADR 0003 section 8) after the long-press delay, until
the finger lifts or the app leaves the front. OK, Back and Home do not repeat.

Every button vibrates once when pressed; a held arrow vibrates when the hold starts, not on each
repeat. The setting that turns it off is in [accessibility](accessibility.md).

## Subtitles and audio track

`lib/screens/track_sheet.dart`, a bottom sheet fed by the tracks of the
[player state](player-link.md):

- each track is named by its language in words, then its title, else "Track 2"
  (`lib/connection/track_names.dart`, a copy of `languageName` of the desktop app: the two apps
  share no interface code);
- "None" comes first for the subtitles; choosing calls `POST /player/subtitles` (`id` null for
  none) or `POST /player/audio-track`;
- the check mark and the selected state move when the TV confirms, not on the press; the list stays
  open;
- with nothing to choose, it says why: nothing plays, no other audio track, no subtitles, tracks
  not listed yet, DVL closed, reconnecting;
- it closes when the film stops.

## Sending the presses

`lib/connection/remote_commands.dart` sends one press at a time, so the TV gets them in the order
they were made:

- a press that waits more than 1 second for the previous one is dropped;
- when a call fails, the presses made meanwhile are dropped: nothing acts on the TV after an outage;
- a held arrow skips its turn while the previous press is on its way, so releasing it stops at once.

A failure shows one `AlertBox` pinned under the scrolled controls, so it is seen without scrolling
and moves no button (and in the track list), replaced by the next failure and removed by the
next press that succeeds. The messages are those of `AppError` ([errors](README.md#errors)).

## Tests

`test/remote_controls_test.dart`, offline on a `FakeDaemon`: each key, the held arrow, the order,
the dropped presses, the errors. `test/track_sheet_test.dart`, with a fake event socket: the
tracks, a change made on the TV, nothing to choose, the film that stops, "Play" and "Pause". `test/accessibility_test.dart` checks the targets, the names and
the 200 % text size.

## Known limits

- Checked on 2026-12-15 on a Samsung Galaxy S8 (Android 8.0, release build) over Wi-Fi against the
  Windows desktop app: every key, a held arrow (7 calls in 1.5 s, none after the release), play,
  pause, 10 s both ways, volume, audio track, subtitles off, and the message of "Nothing playing".
  **Not checked**: how the vibration feels, and TalkBack by ear.
- Checked on 2026-12-23 on an Android emulator: the pad opens the TV settings and switches "Reduce
  animations", Home goes back; Android records a vibration for each press with the setting on, none
  with it off.
- On this phone (740 dp high) the playback, volume and track buttons are below the pad: one scroll
  reaches them. Their names are not seen at a glance.
- The time from a press to the TV is measured with the [latency benchmark](latency-benchmark.md)
  (pause and resume), not with the pad keys: they go through the same daemon and player channel.
- TalkBack gets a single press from an arrow: a long press from a screen reader would have no release
  to stop the repetition.
- shortcut: the daemon computes a seek or a volume step from the last report of the TV, so two
  presses close together can count for one, even sent one after the other. To fix if it is felt in
  use: send the final value from the player state.
- A subtitle file next to the video is only listed once the TV has loaded it.
- No "Menu" button (the API has no such key) and no swipes on the pad.
