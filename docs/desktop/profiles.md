# Desktop app: profiles (« Who is watching? »)

Part of the [desktop app documentation](README.md). User story #130, task #301 (choose a profile at
startup).

The daemon owns the profiles and knows which one is active ([daemon profiles](../daemon/profiles.md)).
The app shows them and makes the chosen one active. It keeps no profile of its own: every screen reads
them again from the daemon.

## The flow

1. Once the daemon answers (`DaemonGate`, see [daemon-connection.md](daemon-connection.md)),
   `ProfileGate` (`lib/profiles_page.dart`) shows « Who is watching? » (`ProfilesPage`, screen T01 of
   the [interface specification](../design/ui-spec.md)).
2. Enter on a profile calls `POST /profiles/{id}/activate`, so every client (the phone too) now
   acts for that profile. `ProfileGate` then shows the home screen, the library today
   (`HomePage`, see [library-and-player.md](library-and-player.md)).

The app opens on this page at every start, and again after the daemon was restarted (the gate
reloads the whole screen).

## « Who is watching? »

- One card per profile, in creation order: its avatar and its name.
- **Initial focus**: the active profile, which is the one used last (the daemon keeps it across
  restarts). On a fresh install, no profile is active yet: the focus is on the first one, « Profile 1 »,
  created by the daemon. A list without any profile cannot happen: the daemon always keeps one.
- **Enter** on a card makes the profile active and opens the home screen. If the daemon refuses, the
  reason is written under the cards, with an icon, and announced; the page stays.
- **Back** asks « Quit DVL? », with the focus on Cancel; Quit closes the app the same way as Quit on
  the daemon error screen (`quitApp` in `daemon_gate.dart`, which stops the daemon if the app started
  it).
- When the profiles cannot be read, the page says so with the reason and a Retry button, which has
  the focus.

## Avatars

`ProfileAvatar` (`lib/profile_avatar.dart`) draws the SVG image of the daemon with `flutter_svg`,
from the URL the daemon returned (`avatar_url`) and with the local token. Without an image, or when
it cannot be loaded, it draws the initial of the name in the `onPrimary` role on a `primary` circle,
half the size of the circle (as the header chip of the specification). The image is not read out:
the card around it carries the name.

## Screen reader and keys

- The title of the page is a heading and is announced when the page opens.
- A card is a button announced « <name>, profile », with its focused state.
- A refused choice is announced with `SemanticsService.sendAnnouncement`, because Orca does not read
  live regions ([accessibility.md](accessibility.md)).
- With the built-in speech synthesis (`--dart-define=SPEECH=true`, Linux), the card that gets the
  focus is read out.
- Everything works with the arrows, Enter and Back; the cards and buttons have the focus look of
  [keyboard-navigation.md](keyboard-navigation.md).

## Tests

`test/profiles_page_test.dart`, with the fake client of `home_page_test.dart`, on a 1920 × 1080
screen; the profile calls of `HttpDaemonClient` are in `test/daemon_client_test.dart`. They are
listed in [run-and-test.md](run-and-test.md). The tests that open the whole app (`pumpApp` in
`home_page_test.dart`) choose the active profile first, as a user does.

## Limits

Listed in [known-limits.md](known-limits.md#profiles).
