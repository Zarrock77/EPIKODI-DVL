# Mobile app: the player state

Part of the [mobile app documentation](README.md).

The phone follows the TV in real time on `/ws/events` ([daemon events](../daemon/events.md)), and
finds the right state again by itself after a network outage.

## API

`session.player` is a `PlayerLink`, a `ValueNotifier<PlayerState>`
(`lib/connection/player_link.dart`). The remote shell calls `start()` and `stop()`; a screen only
reads it:

```dart
ValueListenableBuilder(
  valueListenable: session.player,
  builder: (context, state, _) => ...,
)
```

| `PlayerState` field | Content |
|---|---|
| `link` | `LinkState.connected` or `LinkState.reconnecting` |
| `playerConnected` | Whether the desktop app is registered as the player |
| `playback` | Generated `api.Playback` (title, kind, `positionMs`, `durationMs`, `playing`, `tracks`), null when nothing plays |
| `volume` | Generated `api.Volume`, null until the player reports one |

While `link` is `reconnecting`, the other fields are the last ones known. Each `snapshot` replaces
all of them. Every field of the snapshot and of `playback.started` is kept and given to
`api.Playback.fromJson`, so a field added to the model needs no change here. Unknown events are
ignored.

## Connection

- The socket is `WebSocket` of `dart:io`, with the device token in the `Authorization` header.
- After a cut, it retries after 0.5 s, then twice as long each time, up to 5 s. A snapshot brings
  the delay back to 0.5 s. A connection that takes more than 5 s is given up.
- A gap in `seq` (an event was missed) reconnects at once. The close code `1013` (the daemon dropped
  a slow client) is a cut like another: it waits for the delay, so a phone that is dropped again
  and again does not loop.
- A lost Wi-Fi closes nothing by itself: `pingInterval` is 5 s, so a silent link is closed within
  about 10 s.
- App hidden: the socket is closed. Back in front: it reconnects at once. Coming back from the
  notification shade (where Wi-Fi is switched) also skips a pending wait.
- Phone removed on the TV: the close code `1008` sets `session.unpaired`. A refused handshake does
  not say why, so `GET /player` is called, which sets `unpaired` on a 401. The shell then goes back
  to pairing.

## Accessibility

`LinkChip` says "Connected" or "Reconnecting..." with a different icon for each (not colour only),
in a live region, so TalkBack announces the change.

## Tests

- `test/player_link_test.dart`: against a WebSocket server on the loopback interface: snapshot and
  events, a cut, a `seq` gap, `1013` and its delay (a fake socket: `dart:io` cannot send that code), a phone
  removed, a refused handshake, background and return, `stop`.
- `test/remote_shell_test.dart`: the chip, its live region, and no retry left after the screen.
- Widget tests pass `openSocket: openFake` (`test/fakes.dart`), so they open no real socket.

Limits: [known limits](known-limits.md).
