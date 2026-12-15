# Mobile app: what is playing

Part of the [mobile app documentation](README.md).

A card at the top of the "Remote" tab shows what plays on the TV and how far it is (ui-spec
[section 9](../design/ui-spec.md#9-phone-remote)). `NowPlayingCard`
(`lib/widgets/now_playing_card.dart`) only reads `session.player` ([player state](player-link.md)):
it calls nothing and keeps no state of the TV.

## What it shows

| Situation | Title | Second line | Bar |
|---|---|---|---|
| A media plays or is paused | Its title ("Unknown title" if the player gave none) | "Playing · 6:12 / 14:48" or "Paused · ..." | Yes |
| Unknown duration | Its title | "Playing · 6:12" | No |
| The phone reconnects | The last title | "Reconnecting · 6:12 / 14:48" | Last position |
| The phone reconnects and knows of no media | "Reconnecting to the media center" | | No |
| The TV app is closed | "DVL is closed on the TV" | "Open it to play something" | No |
| Nothing plays | "Nothing playing" | | No |

The position is the last one the daemon sent: the phone does not count on its own, so it stops while
the phone reconnects. From one hour, times read `1:02:03`.

The artwork is the `artwork` of the playback state ([daemon events](../daemon/events.md)), 64 dp.
`DaemonSession.image(path)` reads it from the paired daemon with the device token; only the path and
the query of the value are used, so the token never goes to another host. Without artwork, or if the
image cannot be read, an icon takes its place. The image is replaced, not kept, when the title
changes (no `gaplessPlayback`: the previous poster must not stay next to the new title), and it is
asked again after each return of the connection, so a poster that failed once is retried.

The card does not open anything yet: the full "Now playing" screen of the mockup is out of the scope
of this story.

## Accessibility

- TalkBack reads the card as one sentence ("Spring, playing, 6:12 of 14:48"). The picture and the
  bar add nothing to it.
- The card is a live region only when its title (or its state without a media) changes, so a new
  title is announced with its state ("Spring, playing") and the position, which changes every second,
  is not. The announcement leaves the position out: when a media starts, the TV has not reported its
  resume point or duration yet.
- States are written in words, never shown by colour alone.
- The title wraps, it is never cut. The card takes at most a third of the screen, then scrolls, so a
  large system text does not push the rest of the tab away.
- Nothing is animated.

## Tests

`test/now_playing_card_test.dart`: each state, one sentence and what is announced, artwork read with
the token and its fallback, asked again after a reconnection, no duration, a long title at 200 % on a small phone.
