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

What each key does on the TV is in [keyboard navigation](../desktop/keyboard-navigation.md).

A held arrow repeats about 8 times per second (ADR 0003 section 8) after the long-press delay, until
the finger lifts or the app leaves the front. OK, Back and Home do not repeat.

## Sending the presses

`lib/connection/remote_commands.dart` sends one press at a time, so the TV gets them in the order
they were made:

- a press that waits more than 1 second for the previous one is dropped;
- when a call fails, the presses made meanwhile are dropped: nothing acts on the TV after an outage;
- a held arrow skips its turn while the previous press is on its way, so releasing it stops at once.

A failure shows one `AlertBox` under the buttons, replaced by the next failure and removed by the
next press that succeeds. The messages are those of `AppError` ([errors](README.md#errors)).

## Tests

`test/remote_controls_test.dart`, offline on a `FakeDaemon`: each key, the held arrow, the order,
the dropped presses, the errors. `test/accessibility_test.dart` checks the targets, the names and
the 200 % text size.

## Known limits

- **Not checked on a real phone**, and the time from a press to the TV is not measured yet (target:
  under 200 ms, [latency benchmark](latency-benchmark.md)).
- TalkBack gets a single press from an arrow: a long press from a screen reader would have no release
  to stop the repetition.
- No "Menu" button (the API has no such key) and no swipes on the pad.
