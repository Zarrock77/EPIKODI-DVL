# Desktop app: extensions

Part of the [desktop app documentation](README.md).

The Extensions entry of the [app shell](app-shell.md) lists the installed extensions, and opens the
page of one, where its settings are changed with the keyboard (screens T17 and T19 of the
[interface specification](../design/ui-spec.md)). It also installs an extension from its `.dvlx`
file, once the user has read and accepted what it will be able to do (dialog D2). When an extension
is stopped after a failure, a message says so on the TV. The daemon checks
the packages, keeps the values and sends them to the extension
([daemon: extension runtime](../daemon/extension-runtime.md)); the app only shows them and sends the
answers of the user.

## Files

| File | Role |
|---|---|
| `lib/extensions_section.dart` | `ExtensionsSection` (the list, and the installation under way), `ExtensionPage` (the page of one extension and its settings), `extensionStateWords` |
| `lib/install_page.dart` | `InstallPage` (the packages of the Downloads folder), `InstallDialog` (what one asks for, « Accept and install » or « Cancel ») |
| `lib/extension_permissions.dart` | The sentence of each permission, `permissionSentence`, `refusedSentences` and `neverAllowed` |
| `lib/stopped_extensions.dart` | `StoppedExtensions` (the messages about the stopped extensions, kept until closed), `StoppedExtensionsNotice` (their box), `failureWords` |
| `lib/downloads.dart` | `downloadsFolder` and `downloadedPackages`: the `.dvlx` files of the user |
| `lib/setting_row.dart` | The setting row of ui-spec 6.8 shared with [Settings](settings.md): `SettingRow` (with its measures), `StatusLine`, `SettingSaves` |
| `lib/daemon_client.dart` | `InstalledExtension`, `ExtensionPackage`, `ExtensionSetting`, and `extensions()`, `inspectExtension(path)`, `installExtension(path, permissions)`, `extensionSettings(id)`, `changeExtensionSetting(id, setting, value)` |
| `test/extensions_section_test.dart` | Widget tests: the list and its states, reads that answer out of order or fail after an event, each kind of setting with the arrows and Enter, a refusal, the focus, the labels, 150 % text |
| `test/install_page_test.dart` | The sentences, the Downloads folder, and the installation with the keyboard: accept, Cancel, Back, an invalid package, an extension already installed, a refusal of the daemon, an empty or unreadable folder, a description made to push the lists away, sentences longer than the screen |
| `test/stopped_extensions_test.dart` | The messages with a fake channel: one per failure, several extensions, an old failure, another connection, a film, the keys, the speech; every section under one, three and five messages at 150 % and 200 % text, without overflow and with the focus in sight; the section and Home read again |

## The list

`ExtensionsSection` reads `GET /extensions` when the section opens, and again when the page of an
extension closes, after an installation, and each time the daemon says that an extension changed
([events](daemon-connection.md#what-changes-on-the-daemon-libevent_linkdart)). One row per extension: its name, and under
it « Version 1.2.0 · Running ». The state is always in words:

| State of the daemon | Words |
|---|---|
| `running` | Running |
| `stopped` | Stopped |
| `failed` | Stopped because it did not answer (see [the reasons](#a-stopped-extension)) |
| `installed` | Not started |
| any other (a newer daemon) | Unknown state |

« Install an extension » is above the list ([below](#installing-an-extension)). The first row has
the focus, or that button when there is no extension. Enter opens the page of the extension; Back
there comes back to its row. While the list loads, a progress indicator (none when « Reduce
animations » is on) and « Loading the extensions… »; with no extension, the empty state « No
extension installed »; when the daemon does not answer, an alert with its message and **Retry**,
focused.

## Installing an extension

1. « Install an extension » opens `InstallPage`: the `.dvlx` files of the Downloads folder, the most
   recent first, with their date and size. The folder is `%USERPROFILE%\Downloads` on Windows; on
   Linux the one of `user-dirs.dirs` (`XDG_DOWNLOAD_DIR`), by default `~/Downloads`. An empty or
   unreadable folder says so, with **Read again** (focused) and **Back**.
2. Enter on a file sends it to `POST /extensions/inspect`: the daemon checks the package and answers
   what it asks for, without installing it. A file that is not a valid package shows the first
   problem under its row, with its place (« Cannot be installed: version: must be a semantic
   version… »), and an extension already installed says so: replacing one comes with #146.
3. `InstallDialog` shows the name, the version and the author, then « It will be able to » and
   « It will not be able to », one plain sentence per permission, what no extension can do, and last
   the description. The description is written by the author: it comes after what the daemon
   enforces, its line breaks shown as spaces, so that it can neither push the lists out of the screen
   nor draw a list of its own. **Cancel** and Back install nothing and come back to the row.
4. **Accept and install** comes back to the Extensions section, which sends the file, the
   accepted permissions and the `sha256` that was read to `POST /extensions`. The user may do something else meanwhile. « Installing
   Weather… », then « Weather is installed and running. » or « Weather was not installed: <reason> »
   is written under the button and announced, also when another section is open. One installation at
   a time.

The daemon refuses the installation when the file is not the one that was read (its SHA-256), so a
file replaced after it was shown is not installed, even when it asks for the same permissions; and
when the accepted permissions are not exactly those of the package
([daemon: lifecycle](../daemon/extension-runtime.md#lifecycle)).

| Permission | Sentence |
|---|---|
| `network:api.example.org` | Connect to api.example.org on the internet |
| `storage` | Keep its own files on this computer |
| `library.read` | See the films and series of your library |
| `library.write` | Change the information of your films and series |
| `library.add` | Add videos to your library |
| `playback.read` | Know what you play, and when |
| `player.control` | Pause, resume, stop and move within what plays, and change its volume |
| `widget` | Show a card on the home screen |

Those of `library.read`, `library.add`, `playback.read` and `player.control` still have to be reviewed
by the Product Owner. A
permission the app does not know, of a newer daemon, is shown as it is written, never hidden. An
extension that asks for some hosts shows « Connect to any other site » among what it cannot do.

## A stopped extension

The daemon starts a failing extension again by itself, and stops it at the third failure within
5 minutes ([daemon: failures](../daemon/extension-runtime.md#failures)). Only then does the TV say
« Weather was stopped because it did not answer. The rest of DVL still works. »: a restart that works
shows nothing.

| `reason` of the daemon | Words |
|---|---|
| `cannot_start` | it could not start |
| `crashed` | it crashed |
| `no_answer` | it did not answer |
| `invalid_messages` | it sent messages DVL cannot use |
| `too_much_memory` | it used too much memory |
| `too_much_cpu` | it slowed this computer down |
| any other (a newer daemon) | something went wrong in it |

- **A list on screen stays.** The section reads the list again at each change of an extension; a read
  that fails then keeps the list shown and the focus on its row, as Home keeps its cards. An answer
  older than the one shown is dropped.
- **Once per failure.** `StoppedExtensions` reads the extensions again at each change and keeps the
  failures it told, by extension and time. It lives as long as the app, so an extension stopped
  before a profile is chosen is told once the app shell opens. A failure older than the app is only
  written in the section.
- **Not in the way.** The box is in the app shell, between the header and the content: it covers
  nothing and takes no focus. While a page covers the shell (a film, the page of a movie), nothing is
  shown nor said; the message waits for its end.
- **Room for the content.** The content shrinks under the box, but keeps at least two thirds of the
  area below the header: a longer box (several extensions, large text) makes that area scroll
  instead. What has the focus is then scrolled into sight, also when the box comes
  ([app-shell.md](app-shell.md)).
- **Until it is closed.** Up from the top of the content, or Down from the profile chip, reaches
  « Close »; the focus then goes back to the content ([app-shell.md](app-shell.md#keys)).
- **Several extensions** share the box, the last one at the end. Past three, which happens when they
  all fail for the same cause, the others are counted: « 2 other extensions were stopped: see
  Extensions. »

## The page of an extension

`ExtensionPage` covers the whole screen: the name of the extension as the title, its version and
state under it, then « Settings » and one row per setting of its manifest, in its order. The first
row has the focus. Each kind of setting is drawn as follows:

| Kind | Drawn as | Keys |
|---|---|---|
| `choice` | A value picker (`ValuePicker`, ui-spec 6.8) showing the label of the choice | Left and Right go to the previous or next choice |
| `number` with whole `min` and `max` at most 100 steps apart, and a whole value | A value picker, step 1 | Left and Right |
| any other `number` | A field, « A number, from 0 to 9000. Enter applies it. » under it | Type, then Enter |
| `text` | A field | Type, then Enter |

- A change applies at once: the row shows the new value and « <value>. Setting applied. » is
  announced. Then it is sent (`PATCH /extensions/{id}/settings`, one setting at a time); changes of
  one row are sent in order (`SettingSaves`).
- A field keeps the focus after Enter. Up and Down leave it ([keyboard-navigation.md](keyboard-navigation.md)).
  What is typed in a number field is read with a comma or a dot; anything else is refused before it
  is sent: « Not applied: type a number, such as from 0 to 9000. »
- A refusal of the daemon (a value out of its bounds, a text too long, an extension whose files are
  damaged) is written under the row with an error sign, « Not applied: <reason> », and read out with
  the name of the setting. The settings are then read again, so the row shows the value the daemon
  kept, unless it was changed again meanwhile; the other rows stay as they are, with what is being
  typed in them. The focus stays on the row. When the extension no longer has this setting (it was
  updated meanwhile), the new list replaces the old one.
- An extension without settings shows « No settings » and a **Back** button, focused. Settings that
  cannot be read show an alert with **Retry** (focused) and **Back**.

## Accessibility

- Every row is a single focus stop read as one element: the row of the list says « Weather, version
  1.2.0, Running, 2 of 3 »; a picker row is a slider named after the setting, with its value and
  the values before and after it; a field says the name of the setting as its label and the help under it as its
  hint.
- The focus is the ring of ui-spec 6.1 around the whole row, also while its field is typed in.
- The state of an extension and a refusal are written in words, never shown by a colour alone; a
  refusal has an icon too.
- The names, labels and choices are written by the author of the extension: they wrap. A choice too
  long for its row wraps under its chevrons; the tests check 150 % text without overflow.
- In the installation dialog, « It can » and « It cannot » are said on every line: neither the icon
  nor its colour is needed. The dialog is named after its title. The focus starts on « Accept and
  install », since the sentences are just above (ui-spec 6.11). When they are longer than the screen
  (many hosts, a large text size), it starts on them instead: Up and Down scroll them, then leave
  toward the buttons, which stay visible.
- The message about a stopped extension is announced once (`announce`), with an icon and words. Its box
  is not a live region, which would read it a second time.
- Each change and each refusal is announced (`announce`), so the built-in speech and a screen reader
  say it ([screen-reader-check.md](screen-reader-check.md)).

## Known limits

- Removing, starting, stopping or replacing an extension is not on this screen yet (the catalogue T18
  is not built).
- Only the Downloads folder is read, not its subfolders; choosing any file comes with #146. On
  Windows, a Downloads folder moved to another place is not followed.
- Only the first problem of an invalid package is shown.
- The button that starts a stopped extension again comes with #146.
- The page of an extension keeps the state it had when it was opened.
- A failure is compared with the time the app started: with a daemon on another machine whose clock is
  late, a failure of the first moments may be told in the section only.
- A setting is sent alone: changing two values is two requests, and the extension gets
  `settings.changed` twice.
- A refused value in a field is replaced by the value the daemon kept: what was typed is lost.
- The labels of the extensions are not translated; they are shown as the manifest writes them.
- `extension_permissions.dart` (`shortcut:`): « reach the other devices of the house » holds for IPv4
  and `[::1]` only. Deno 2.9.8 cannot deny the private IPv6 ranges
  ([daemon: known limits](../daemon/extension-runtime.md#known-limits)), so a granted host that
  resolves to such an address is reached. To tell the Product Owner with the sentences.
- Checked in the semantics tree of the widget tests, not yet with NVDA or Orca.
