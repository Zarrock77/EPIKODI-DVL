# Desktop app: app shell (menu, header, sections)

Part of the [desktop app documentation](README.md).

The app shell (`lib/app_shell.dart`, `AppShell`) is the frame around every screen, as drawn in the
[interface specification](../design/ui-spec.md) (sections 3.2 and 6.3 to 6.5): the menu on the left,
the header at the top, the content of the open section, and the key hint bar at the bottom.
`SalonApp` opens it as its first page. Pages that cover the whole screen (the player, the page of a
series, the sources page, dialogs) are pushed over it.

## Sections

The menu lists the sections of `ShellSection`, in this order: Home, Movies, Series, Music, Podcasts,
Favourites, Extensions, then Search and Settings at the bottom. The app opens on Home.

A section that is not built yet shows its title and an empty state that says so. Movies and Series
are poster grids ([library-and-player.md](library-and-player.md)). Settings shows the settings screen
([settings.md](settings.md)), whose panel goes back to its tab list before the menu. Extensions lists
the installed extensions ([extensions.md](extensions.md)). Home is the
[home screen](home-screen.md).

When a source is added or removed (from the Sources tab of Settings, or from the empty or error state
of a grid), the shell tells Movies and Series to read the library again (`SourcesChanged`).

## Keys

| Where the focus is | Key | Effect |
|---|---|---|
| Menu | Up, Down | Previous or next entry. Up from the first entry goes to the profile chip of the header; at the last entry, the focus stays. |
| Menu | Right | Goes into the open section: to the element focused there last, or its first one. |
| Menu | Enter (or a click) | Opens the section of the entry and puts the focus in it. A section with nothing to focus keeps the focus on its entry; a section still loading takes it once loaded, unless the user moved to another entry meanwhile. |
| Menu | Back | Opens Home, with the focus in it as Enter does. On Home it does nothing (the « Quit DVL? » dialog is not built). |
| Content | Arrows | Move in the content. Left at its left edge goes to the menu. Up at its top goes to « Close » of the message, when there is one. |
| Content | Back | Goes to the menu, on the entry of the open section. |
| Profile chip | Enter (or a click) | Opens the profile menu ([profiles.md](profiles.md#switching-profile-from-the-app)). |
| Profile chip | Down, Left, Back | Go to the menu, on the entry of the open section; Down goes to « Close » of the message, when there is one. Up and Right do nothing. |
| « Close » of the message about a [stopped extension](extensions.md#a-stopped-extension) | Enter (or a click) | Closes the message; the focus goes to the content. |
| « Close » of the message | Arrows, Back | Up goes to the profile chip, Down to the content, Left and Back to the menu. |
| Anywhere | Tab | Reading order (ui-spec 8): the content, then the profile chip, the menu entries, then the content again. |

Each section keeps its last focused element: coming back to it (Right, Enter on its entry, or after
the player) restores that element. Dialogs and the player keep the default Back of
[keyboard-navigation.md](keyboard-navigation.md): they close.

## How it works

- Every section opened once stays built, hidden (`Offstage`, `ExcludeFocus`, tickers off) while
  another one is shown. Its content sits in its own `FocusScope`, which remembers the focused element.
  When a section opens for the first time, the element marked `autofocus` (the first poster of a
  grid, the first row of Settings) takes the focus once it is loaded.
- That late autofocus never pulls the focus out of the menu (WCAG 3.2.1): it applies only while the
  user waits on the entry they opened (or after Right). A section whose content has not had the focus
  yet stays out of reach of the focus (`ExcludeFocus`) while the user moves on in the menu, so its
  autofocus is dropped. Right or Enter then go into it, to its first element; Tab from the menu skips
  it until then.
- The menu and the content put their own actions in an `Actions` widget: the arrows of the menu
  (`DirectionalFocusIntent`) move between entries only, and Back (`BackAction(onBack)` from
  `focus_navigation.dart`) goes to the menu or to Home instead of closing the page.
- At the end of a section, Tab goes on to the menu (`TraversalEdgeBehavior.parentScope`), so the
  content is not a keyboard trap.
- The message about a [stopped extension](extensions.md#a-stopped-extension) and the sections share
  the area below the header, a `CustomScrollView`. The sections get what the message leaves, but at
  least two thirds of the area; past that, the area scrolls. While a message is shown, each move of
  the focus, and the message itself, bring what has the focus into the middle of the area when it is
  not wholly in sight, ring included (`Scrollable.ensureVisible`, also in the scroll view of the
  section). Without a message, the area does not scroll.
- The header shows the clock (24 hours, no seconds), updated at each new minute, then the active
  profile (ui-spec 6.4): its avatar (`ProfileAvatar`, its image or its initial), its name and a
  chevron on a pill, a button read as « Camille, profile, opens a menu ». `ProfileGate` gives the
  shell the profile chosen on « Who is watching? »; another one makes Home read its rows again
  ([home-screen.md](home-screen.md#reading-again)). The chip opens the profile menu, which leads back
  to « Who is watching? » to switch or manage the profiles; the shell then gives `ProfileGate` the
  profile active on the daemon (`onProfileChanged`) and opens Home when it is another one
  ([profiles.md](profiles.md#switching-profile-from-the-app)).
- The chip counts as part of the menu for the late autofocus above: a section that loads while the
  focus is on the chip does not take it.
- The key hint bar shows only the keys that do something where the focus is: in the menu « ↑ ↓ →
  Move » (« ↑ ↓ Move » when the open section is not built yet, as Right has nothing to go to),
  « Enter Open » and, outside Home, « Back Home »; in the content « ← ↑ → ↓ Move »,
  « Enter Choose », « Back Menu »; on the profile chip « ← ↓ Move », « Enter Open », « Back Menu ».
  It wraps on a narrow window instead of overlapping.

## Look

- Measures are the canvas pixels of the specification (menu 300 wide, entries 252 × 64 every 76 px
  from y 150, Search at y 858 and Settings at y 934, content from x 372 to x 1824, key hint bar at
  y 1000). They are named constants at the top of `app_shell.dart`, scaled to the screen with the
  rest of the app ([default-theme.md](default-theme.md#scale)). At a large text size, the labels of
  the menu wrap and the menu scrolls.
- Colours are the roles of the current theme ([default theme](default-theme.md#colour-roles)): menu
  `menuBackground`, active entry `surface2`, marker `accent`, text `text`, inactive labels
  `textSecondary`.
- The top of the menu shows the DVL symbol and wordmark (`assets/logo/`, ui-spec 6.3), read
  « DVL » once by a screen reader.
- The active entry has a fill, a 6 × 36 marker bar and a bold label, so it is not shown by colour
  alone. The focused entry has the focus ring of the specification (`FocusRing` in
  `focus_style.dart`: the ring of the theme, 5 px 6 px outside the element in Veillée).
- The menu scrolls when the window is too short for it, just enough to show the focused entry with
  its whole ring (the entry grown by the ring's `DvlFocus.extent`, given to `showOnScreen`).

## Screen reader

- The menu is a `navigation` region named « Main menu ». Each entry is a link with its name, its
  focused state and its selected state (the open section).
- The content of the open section is the `main` region, named after the section. The title of a
  section that is not built yet is a heading of level 1.
- The product name at the top of the menu is read « DVL »: it is not a link, so it does not say
  where it would go. The key hint bar is not read: the specification keeps it out of the reading
  order.
- With the [built-in speech](screen-reader-check.md#built-in-speech-synthesis) on, the entry that gets the focus is read with its role and state
  (« Movies, link, selected » for the open section), and the name of a section when the focus
  enters it (« Home. Big Buck Bunny, 2008, movie, 1 of 3, button »).

## Tests

`test/app_shell_test.dart` and `test/settings_page_test.dart`, listed in
[run-and-test.md](run-and-test.md). The tests run on the 1920 × 1080 canvas (`useTvScreen` in
`test/fake_client.dart`).

## Limits

Listed in [known-limits.md](known-limits.md#app-shell).
