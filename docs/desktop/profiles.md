# Desktop app: profiles (« Who is watching? »)

Part of the [desktop app documentation](README.md). User story #130, tasks #301 (choose a profile at
startup), #302 (create, rename and delete a profile) and #303 (switch profile from the home screen);
user story #131, tasks #455 (leave a child profile) and #456 (create and change one).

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

- the avatar, the name and the role of the active profile (« Adult », « Child, all ages » or « Child, up
  to 12 »), then two options, « Switch profile » (which has the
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

- One card per profile, in creation order: its avatar and its name, and for a child profile an icon
  and « Child ». Then the « Add a profile » card,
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

## Leaving a child profile

While a child profile is active, choosing another profile asks for the code of the child, at startup
and from the profile menu. The daemon decides ([daemon profiles](../daemon/profiles.md)): the app
first asks without a code, and shows the code screen only when the answer is `pin_required`. Choosing
the child profile that is already active needs no code.

The **code screen** (`ProfileCodePage`, `lib/profile_code.dart`, screen T02 of the
[interface specification](../design/ui-spec.md)) says whose code it is, then shows the code field,
« Cancel » and « Confirm ». The focus starts on the first digit. Back and Cancel return to the list:
the child profile stays active. The right code opens the profile chosen.

The **code field** (`CodeField`) has one box per digit. It works with a keyboard, and with the arrows
and OK alone, because the remote of the phone sends no digits:

| Key | Effect |
|---|---|
| 0 to 9 | Fills the box and goes to the next one. The key is read by its place, so the digit row of a French keyboard needs no Shift |
| Up, Down | Change the digit, from 9 to 0 and back. An empty box starts at 0 with Up, at 9 with Down |
| Right, Left | Next and previous box; Right on the last box leaves the field |
| Enter, OK | Confirms, or goes to the first empty box and says that the code has 4 digits |
| Backspace | Empties the box, or the one before; with nothing left to empty, goes back |

**The code is a secret**: a typed digit shows as a dot, and neither the screen reader nor the built-in
speech says it. The digit being chosen with Up and Down is written and read out, otherwise nobody
could choose it; it turns into a dot when the focus leaves its box.

**Refusals** (E06) are written in an alert, announced at once, the boxes are emptied and the focus
goes back to the first one:

- a wrong code: « Wrong code. Type the code again. »;
- too many wrong codes: the time to wait, from the `Retry-After` of the daemon (`retryAfter` of
  `DaemonException`), in seconds under a minute, then in minutes rounded up;
- no answer of the daemon: the reason, and the code can be sent again.

A refusal that is not about the code goes back to the list, where it is written as any other.

**Adding and managing the profiles** wait until the child profile is left, as the daemon asks:
« Add a profile » and « Manage profiles », here and in the profile menu, write and announce « Leave the
child profile <name> first: choose another profile and type the code. » The manage mode also stops by
itself when the active profile becomes a child one, or when a child profile takes over after the
deletion of the active one.

`withProfileCode` is the way to send a request that may need the code: it asks the daemon, shows the
code screen if needed, and gives the answer back.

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
- **Child profile**: a switch, off for a new profile. Its description says what a child does not see:
  the movies and series above the maximum rating, and those without a rating
  ([daemon profiles](../daemon/profiles.md#what-a-child-profile-sees)). When it is on, three rows follow:
    - **Maximum rating**: « All ages » (the strictest, for a new child profile), « 10 », « 12 » or « 16 »,
      a value picker as in the [settings](settings.md);
    - **Code** and **Code again**: two [code fields](#leaving-a-child-profile). Enter goes from the
      first to the second, then to Save; Left on the first digit goes back up. For a profile that is
      already a child they are « New code » and « New code again », and leaving both empty keeps the
      present code.
- **Save** sends the name (spaces around it removed), the avatar, and the rating and the code of a
  child. An empty name, a missing code and two codes that differ are refused before asking the daemon.
  Both codes are hidden, so they are emptied and typed again. Once saved, the list comes back with
  the focus on that profile.
- **Refusals** are written next to what must be fixed, which gets the focus, and announced: a name
  another profile has, under the name; the last adult profile, under the switch; anything else (the
  daemon does not answer) above the buttons, and the focus stays.
- **An existing child profile** asks its present code to be changed or deleted, on the code screen,
  after Save or after the confirmation of the deletion. Back from it returns to the form, with what
  was typed in it.
- **Cancel** or Back leaves without saving.
- **Delete the profile** (on an existing profile only) asks « Delete <name>? », says that its
  history, its playback progress and its settings will be deleted, and has the focus on Cancel. Once
  deleted, the list comes back with the focus on the first profile. The daemon refuses to delete the
  last profile and the last adult one: its reason is written above the buttons and announced.

## Avatars

`ProfileAvatar` (`lib/profile_avatar.dart`) draws the SVG image of the daemon with `flutter_svg`,
from the URL the daemon returned (`avatar_url`, `url`) and with the local token. Without an image,
or when it cannot be loaded, it draws the initial of the name in the `onAccent` role on an
`accent` circle, half the size of the circle (as the header chip of the specification). The image
is not read out: the card around it carries the name.

## Screen reader and keys

- The title of the page is a heading and is announced when the page opens, and again when the mode
  changes; the form announces its title too.
- A card is a button announced « <name>, profile, 1 of 2 » (« <name>, edit the profile, 1 of 2 » in
  the manage mode), with its focused state; a child profile is « <name>, child profile, 3 of 3 »; « Add a profile » is announced as written. An avatar choice is
  announced « <name>, avatar » with its selected state.
- Refusals are announced with `announce` (`lib/speech.dart`), because Orca does not read live
  regions ([accessibility.md](accessibility.md)).
- A box of the code is an adjustable control announced « Code, digit 2 of 4 » with its value: « empty »,
  « hidden digit », or the digit while it is being chosen.
- The profile chip is a button announced « <name>, profile, opens a menu ». The profile menu is a
  route named « <name>, <role>, profile menu », the name is a heading, and each option is a button named by
  its label.
- With the [built-in speech](screen-reader-check.md#built-in-speech-synthesis) on, the card, the chip and the option of the menu that get the focus are
  read out, after the title of the screen or the name of the menu on the way in (« Who is watching?
  Camille, profile, 1 of 2, button »).
- Everything works with the arrows, Enter and Back; the cards and buttons have the focus look of
  [keyboard-navigation.md](keyboard-navigation.md).

## Tests

`test/profiles_page_test.dart`, `test/profile_form_test.dart`, `test/profile_menu_test.dart` (the
chip, the menu and the switch, through the whole app) and `test/profile_code_test.dart` (the code
screen, with the keyboard and with the keys of the phone) and `test/child_profile_form_test.dart` (the
child profile in the form, on the cards and in the menu), with the fake client of `fake_client.dart`, on
a 1920 × 1080 screen; the profile calls of `HttpDaemonClient` are in
`test/daemon_client_test.dart`. They are listed in [run-and-test.md](run-and-test.md). The tests
that open the whole app (`pumpApp` in `fake_client.dart`) choose the active profile first, as a
user does.

## Limits

Listed in [known-limits.md](known-limits.md#profiles).
