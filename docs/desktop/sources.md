# Desktop app: sources screen

Part of the [desktop app documentation](README.md). User story #82, task #270; the share form
is user story #89, task #364; « Scan again » and the state of the information are user story #442,
task #444.

The sources are the local folders and network shares the library is made of. They are saved by the
daemon ([its API](../daemon/api.md)); the app only shows them and sends the user's choices.

## Where it is

- **Empty library**: Movies and Series say « The library is empty » and their only button, « Add a
  source », has the focus ([library-and-player.md](library-and-player.md)). It runs the add steps
  below, then the grids read the library again.
- **Settings**: « Manage the sources », in the « Sources » tab, opens the sources page (`SourcesPage`)
  ([settings.md](settings.md)). Back returns to the row, and the grids read the library
  again, so the media of a removed source leave them. The « Sources » button of the error state of a
  grid opens the same page.

The page is a page of its own; it moves under the administration screens of the settings (T30) with
their story (see [known-limits.md](known-limits.md)).


## Files

| File | What is in it |
|---|---|
| `lib/sources_page.dart` | `SourcesPage` (list, progress, scan again, removal), `showAddSource` (the add steps), `FolderPicker`, `SharePage` (the network share form) |
| `lib/daemon_client.dart` | `sources()`, `addSource()`, `checkSource()`, `removeSource()`, `startIndex()`, `indexProgress()`, `folders()` and their models `Source`, `IndexProgress`, `Enrichment`, `FolderList`, `Folder` |
| `lib/settings_page.dart`, `lib/library_section.dart` | Where the page and the add steps are opened from, and the library read again after |

## How it works

- **List**: one row per source with its name, kind ("Local folder" or "Network share") and
  location (the source of an extension reads "Videos of an extension · removed with the
  extension", with no address and no "Remove" button), the state of its scan written out with an icon ("Scan running: 12 files found so
  far", "Scan done", "Scan failed: reason", "No scan running") and the time of its last
  complete scan. While a source is being indexed, or its information fetched, the page asks the
  daemon again every second (`SourcesPage(pollEvery:)`) and stops once nothing runs.
- **State of the information** (synopses, posters): the index is followed by the
  [enrichment](../daemon/enrichment.md#progress), whose state is written under the one of the scan,
  with an icon:

  | State of the daemon | What is written |
  |---|---|
  | `running` | « Fetching the information and the posters… » |
  | `done` | « Information and posters up to date » |
  | `no_token`, with titles left to look up | « Information missing: no TMDB token is set… », and what to do ([user guide](../user/film-information.md)) |
  | `token_refused` | « Information missing: TMDB refused the token of DVL… », and what to do: install the latest version of DVL, or check the personal token if one is set. Never the internet connection, which is not the cause |
  | `unavailable`, `failed` | « Information incomplete: some of it could not be fetched from TMDB… », and to scan again later |
  | `idle`, `no_token` with nothing left, or a scan running | Nothing: no information is known to be missing, or the state is the one of the scan before |

  A missing token is still told after a restart of the daemon, unlike the other states.
- **Scan again**, on each source: starts its index (`POST /sources/{id}/index`) without removing it,
  so the watch marks and the resume points stay ([progress](../daemon/progress.md)). It is what to do
  after files were added or a TMDB token was set. Unavailable while a scan of this source runs; it is
  available again while the information is fetched (the daemon then fetches once more after). A scan
  started meanwhile from somewhere else answers `409`: « Films is already being scanned: wait for the
  end of this scan. » is written on the page, and the row shows the scan that runs. The source of an
  extension has it too, without « Remove »: the extension is asked for its videos again.
- **Add** (`showAddSource`):
  1. a dialog asks the kind: "A folder of this computer" or "A network share (WebDAV)";
  2. for a folder, a dialog asks the content: "Movies", "Series" or "Movies and series"
     (`movies`, `series`, `mixed`);
  3. `FolderPicker` starts on the roots of the daemon's machine (`GET /folders`, the drives on
     Windows). Enter on a folder opens it; the "Up" row goes to the folder above (or back to the
     drives at a root); "Use this folder", above the list, saves the folder shown
     (`POST /sources`, kind `local`, named after the folder, cut at 64 characters). The daemon
     starts its index at once, and the sources page shows its progress.
  4. for a share, `SharePage` (ui-spec T31) asks, from top to bottom:
     - the **address**, prefilled with the demo share (`defaultShareUrl`,
       [configuration.md](configuration.md));
     - an optional **user name** and **password**; the password is hidden until the « Show the
       password » chip is chosen. A password without a user name is refused by the form itself,
       under the user name, before any call (the daemon refuses it too);
     - the **name**, the host of the address until the user types one (64 characters at most);
     - **what the share holds**: « Movies », « Series » or « Movies and series » (the default);
     - then « Cancel », « Test the connection » (`POST /sources/check`, nothing saved) and « Add
       the share » (`POST /sources`, which runs the same check first).

     The outcome is written under the buttons with an icon: « The connection works » (check),
     « Login refused » (lock), « Unreachable » (cloud off) or « Not a share » (folder off), each
     with what to do. A refusal is also written under the field to fix (the address, or the user
     name for a login), which takes the focus. The codes come from the daemon
     ([its error codes](../daemon/control-api.md#error-codes)); an address the daemon refuses
     (`invalid_body`) shows its sentence. Once the share is added the page closes, and the
     sources page shows it with its index progress.
- **Remove**: a confirmation, "Remove <name>?", says the media of this source will leave the
  library and that its files stay where they are. Cancel has the focus. The daemon refuses while the
  source is being indexed (409); the reason is written out on the page.

The daemon lists only folders, never files, and only for the local token.

## Keys

Only the arrows, Enter and Back (Escape) are needed; the shared keys are described in
[keyboard-navigation.md](keyboard-navigation.md).

- On the sources page, Down from « Add a source » goes to « Scan again » of the first source, Right to
  its « Remove ».
- In the picker the first folder has the focus when a folder opens; in a folder without sub folders
  the focus is on "Up", and "Use this folder" is just above it.
- Back closes the dialog or the page on top, at any step: nothing is saved before "Use this
  folder" or "Add the share". While « Add the share » waits for the daemon (it checks the share
  first, which can take up to its [listing limits](../daemon/network-sources.md#listing-limits)),
  Back and « Cancel » do not close the form: the daemon would still save the share, and the list
  behind would not show it. They announce « The share is being added: wait for the answer. »
  (assertive) instead.
- In the share form the address has the focus first. Up and Down leave a text field (Left and
  Right stay in it, for the cursor); Down from a field reaches the control nearest below it.
  Enter in any field adds the share; Enter on a chip chooses it.

## Accessibility

- Every folder row is a button named after its folder and its place in the list (« Films, 1 of 2 »,
  `FocusableCard`), flagged focused for the screen reader.
- The buttons of a source are named « Scan <name> again, 1 of 2 » and « Remove <name>, 1 of 2 »: the name of the source is in
  the spoken label, not only in the tooltip, which NVDA does not read.
- « Scan again » keeps the focus while it is unavailable, and is then read as such (in directional
  navigation, a disabled button can be focused). The start of the scan is announced, then its end,
  then the end of the fetching, each with the states written on the row: « Films. Scan done: 5 files
  found. Fetching the information and the posters… ». The ends of several sources read at once make one
  announcement.
- The current folder ("Current folder: C:\Films") is a live region: it is read when it changes.
- Errors are written out with an icon in a live region: an unreadable folder (403 from
  `GET /folders`; the folder shown stays), a folder or share the daemon refuses (the first reason of
  a 422 body is shown, not a generic message), a removal refused.
- In the share form every field and button has the focus ring of ui-spec 6.1 and a spoken
  name; the chips are buttons with a selected state (the content, and « Show the password »).
  The title is announced on arrival. Each outcome is written with an icon, never shown by a
  colour alone; a refusal is announced at once (assertive announcement), a success politely.
  The outcome line is not a live region, so it is read once.
- The scan state is text with an icon, never a colour; "Use this folder" is disabled on the drive
  list (nothing to save there) and stays focusable so it can be read.
- No animation is added; the focus ring and the card growth are those of
  [focus_style.dart](keyboard-navigation.md), which follow « Reduce animations »
  ([settings.md](settings.md#reduce-animations)).

## Tests

`test/sources_page_test.dart`, with the fake client of `test/fake_client.dart`. The folder picker,
its content type dialog, the list of sources and the share form (also after a refusal) pass
`expectReadableFocus`
([accessibility.md](accessibility.md#checked-by-the-tests)):

- the folder picker and the content type: from the empty library, the keys only add a local folder,
  with the content chosen, and the movies are read again;
- Back leaves the picker without adding anything;
- an unreadable folder is written out and the folder shown stays;
- a refusal by the daemon keeps the picker and says why;
- the list shows the kind, the last scan and the scan progress, asked again while it runs;
- the removal confirmation has the focus on Cancel, and Back returns to the « Sources » row; the
  « Remove » button is named after its source;
- a removal refused by the daemon is written out;
- scan again, with the keys only: unavailable while it runs, the focus kept, the start and the ends
  announced, the `409` written out, the name of the action, each state of the information;
- the share form: a full add with a login using the keys only (the name follows the host, a
  content chip, Enter), the connection test and its outcome, a refused login (under the user
  name, focused, announced), an unreachable share (under the address), Back without saving, a
  password without a user name refused before any call, Cancel and Back waiting while the share is
  added (then the list shows it), and the password hidden until « Show the password ».

`test/daemon_client_test.dart` checks the new calls against a fake HTTP adapter and the 422 reason.
