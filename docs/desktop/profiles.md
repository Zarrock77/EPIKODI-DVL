# Desktop app: profiles (« Who is watching? »)

Part of the [desktop app documentation](README.md). User story #130, tasks #301 (choose a profile at
startup), #302 (create, rename and delete a profile) and #303 (switch profile from the home screen).

The daemon owns the profiles and knows which one is active ([daemon profiles](../daemon/profiles.md)).
The app shows them, makes the chosen one active, and lets the household add, change and delete them.
It keeps no profile of its own: every screen reads them again from the daemon.

## The flow

1. Once the daemon answers (`DaemonGate`, see [daemon-connection.md](daemon-connection.md)),
   `ProfileGate` (`lib/profiles_page.dart`) shows « Who is watching? » (`ProfilesPage`, screen T01 of
   the [interface specification](../design/ui-spec.md)).
2. Enter on a profile calls `POST /profiles/{id}/activate`, so every client (the phone too) now
   acts for that profile. `ProfileGate` then shows the app shell, on Home
   (`AppShell`, see [app-shell.md](app-shell.md)).
3. « Add a profile » and the manage mode open the profile form (`ProfileFormPage`,
   `lib/profile_form.dart`). Back on the list, it is read again from the daemon.

The app opens on this page at every start, and again after the daemon was restarted (the gate
reloads the whole screen). Once in the app, the profile chip of the header opens it again (below).

## Switching profile from the app

The header of the app shell shows the active profile on a chip ([app-shell.md](app-shell.md)). It
takes the focus with Up from the first menu entry, and Enter opens the **profile menu** (`ProfileMenu`,
`lib/profile_menu.dart`, dialog D1 of the [interface specification](../design/ui-spec.md)):

- the avatar and the name of the active profile, then two options, « Switch profile » (which has the
  focus) and « Manage profiles », then « Close ». Back or Close closes the menu and the focus goes
  back to the chip.
- **Switch profile** opens « Who is watching? » above the shell; **Manage profiles** opens it in the
  manage mode. Opened that way, Back goes back to the app (it does not ask « Quit DVL? »), whatever
  the mode, and Enter on a card makes that profile active and goes back to the app too.
- When that page closes, the shell asks the daemon which profile is active (`GET /profiles/active`)
  and gives it to `ProfileGate`, which keeps the active profile of the TV. The header follows a
  renamed profile, and the profile the daemon made active after the deletion of the active one.
- **Another profile** opens Home, which reads all its rows again in place for that profile
  ([home-screen.md](home-screen.md#reading-again)), with the focus in it. The same profile leaves the
  open section as it was.

The data the switch changes is kept per profile by the daemon, never by the app
([daemon profiles](../daemon/profiles.md#data-kept-per-profile)).

## « Who is watching? »

- One card per profile, in creation order: its avatar and its name. Then the « Add a profile » card,
  and the « Manage profiles » button below.
- **Initial focus**: the active profile, which is the one used last (the daemon keeps it across
  restarts). On a fresh install, no profile is active yet: the focus is on the first one, « Profile 1 »,
  created by the daemon. A list without any profile cannot happen: the daemon always keeps one.
- **Enter** on a card makes the profile active and opens the home screen. If the daemon refuses, the
  reason is written under the cards, with an icon, and announced; the page stays.
- **Manage profiles** switches the same page to the manage mode: the title becomes « Manage
  profiles », each card shows « Edit » under the name, and Enter on a card opens its form. The button
  becomes « Done » and keeps the focus. Back also leaves the manage mode.
- **Back** asks « Quit DVL? », with the focus on Cancel; Quit closes the app the same way as Quit on
  the daemon error screen (`quitApp` in `daemon_gate.dart`, which stops the daemon if the app started
  it).
- When the profiles cannot be read, the page says so with the reason and a Retry button, which has
  the focus.

## The profile form

- Title « Add a profile » or « Edit the profile ».
- **Name**: a text field that has the focus at start, 30 characters at most (the limit of the daemon,
  shown by its counter). Enter goes on to the avatars.
- **Avatar**: « No image » (the initial of the name on a circle, the default), then every image of
  `GET /avatars`, in the order the daemon gives. Each choice is a card with the image and its name
  written under it; the chosen one also shows a check mark and « Chosen ». The arrows move between
  them, Enter chooses. The credit « Animal avatars: Twemoji, CC BY 4.0 » is written under the choices,
  as their licence asks. If the list cannot be read, the form says so and the profile can still be
  saved with its initial.
- **Save** sends the name (spaces around it removed) and the avatar. An empty name is refused before
  asking the daemon. A refusal of the daemon (a name another profile already has, for example) is
  written under the field, announced, and the focus goes back to the field. Once saved, the list
  comes back with the focus on that profile.
- **Cancel** or Back leaves without saving.
- **Delete the profile** (on an existing profile only) asks « Delete <name>? », says that its
  history, its playback progress and its settings will be deleted, and has the focus on Cancel. Once
  deleted, the list comes back with the focus on the first profile. The daemon refuses to delete the
  last profile: its reason is written next to the buttons and announced.

## Avatars

`ProfileAvatar` (`lib/profile_avatar.dart`) draws the SVG image of the daemon with `flutter_svg`,
from the URL the daemon returned (`avatar_url`, `url`) and with the local token. Without an image,
or when it cannot be loaded, it draws the initial of the name in the `onPrimary` role on a
`primary` circle, half the size of the circle (as the header chip of the specification). The image
is not read out: the card around it carries the name.

## Screen reader and keys

- The title of the page is a heading and is announced when the page opens, and again when the mode
  changes; the form announces its title too.
- A card is a button announced « <name>, profile, 1 of 2 » (« <name>, edit the profile, 1 of 2 » in
  the manage mode), with its focused state; « Add a profile » is announced as written. An avatar choice is
  announced « <name>, avatar » with its selected state.
- Refusals are announced with `SemanticsService.sendAnnouncement`, because Orca does not read live
  regions ([accessibility.md](accessibility.md)).
- The profile chip is a button announced « <name>, profile, opens a menu ». The profile menu is a
  route named « <name>, profile menu », the name is a heading, and each option is a button named by
  its label.
- With the [built-in speech](screen-reader-check.md#built-in-speech-synthesis) on, the card, the chip and the option of the menu that get the focus are
  read out, after the title of the screen or the name of the menu on the way in (« Who is watching?
  Camille, profile, 1 of 2, button »).
- Everything works with the arrows, Enter and Back; the cards and buttons have the focus look of
  [keyboard-navigation.md](keyboard-navigation.md).

## Tests

`test/profiles_page_test.dart`, `test/profile_form_test.dart` and `test/profile_menu_test.dart` (the
chip, the menu and the switch, through the whole app), with the fake client of `fake_client.dart`, on
a 1920 × 1080 screen; the profile calls of `HttpDaemonClient` are in
`test/daemon_client_test.dart`. They are listed in [run-and-test.md](run-and-test.md). The tests
that open the whole app (`pumpApp` in `fake_client.dart`) choose the active profile first, as a
user does.

## Limits

Listed in [known-limits.md](known-limits.md#profiles).
