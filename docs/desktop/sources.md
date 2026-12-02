# Desktop app: sources screen

Part of the [desktop app documentation](README.md). User story #82, task #270.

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
| `lib/sources_page.dart` | `SourcesPage` (list, progress, removal), `showAddSource` (the add steps), `FolderPicker`, the WebDAV form of the POC |
| `lib/daemon_client.dart` | `sources()`, `addSource()`, `removeSource()`, `indexProgress()`, `folders()` and their models `Source`, `IndexProgress`, `FolderList`, `Folder` |
| `lib/settings_page.dart`, `lib/library_section.dart` | Where the page and the add steps are opened from, and the library read again after |

## How it works

- **List**: one row per source with its name, kind ("Local folder" or "Network share") and
  location, the state of its scan written out with an icon ("Scan running: 12 files found so
  far", "Scan done", "Scan failed: reason", "No scan running") and the time of its last
  complete scan. While a source is being indexed the page asks the daemon again every second
  (`SourcesPage(pollEvery:)`) and stops once no index runs.
- **Add** (`showAddSource`):
  1. a dialog asks the kind: "A folder of this computer" or "A network share (WebDAV)";
  2. for a folder, a dialog asks the content: "Movies", "Series" or "Movies and series"
     (`movies`, `series`, `mixed`);
  3. `FolderPicker` starts on the roots of the daemon's machine (`GET /folders`, the drives on
     Windows). Enter on a folder opens it; the "Up" row goes to the folder above (or back to the
     drives at a root); "Use this folder", above the list, saves the folder shown
     (`POST /sources`, kind `local`, named after the folder, cut at 64 characters). The daemon
     starts its index at once, and the sources page shows its progress.
  4. for a share, the WebDAV form of the POC (address, optional login) is shown, until #89 reworks
     it.
- **Remove**: a confirmation, "Remove <name>?", says the media of this source will leave the
  library and that its files stay where they are. Cancel has the focus. The daemon refuses while the
  source is being indexed (409); the reason is written out on the page.

The daemon lists only folders, never files, and only for the local token.

## Keys

Only the arrows, Enter and Back (Escape) are needed; the shared keys are described in
[keyboard-navigation.md](keyboard-navigation.md).

- In the picker the first folder has the focus when a folder opens; in a folder without sub folders
  the focus is on "Up", and "Use this folder" is just above it.
- Back closes the dialog or the page on top, at any step: nothing is saved before "Use this
  folder" or "Connect".

## Accessibility

- Every folder row is a button named after its folder and its place in the list (« Films, 1 of 2 »,
  `FocusableCard`), flagged focused for the screen reader.
- The « Remove » button of a source is named « Remove <name>, 1 of 2 »: the name of the source is in
  the spoken label, not only in the tooltip, which NVDA does not read.
- The current folder ("Current folder: C:\Films") is a live region: it is read when it changes.
- Errors are written out with an icon in a live region: an unreadable folder (403 from
  `GET /folders`; the folder shown stays), a folder or share the daemon refuses (the first reason of
  a 422 body is shown, not a generic message), a removal refused.
- The scan state is text with an icon, never a colour; "Use this folder" is disabled on the drive
  list (nothing to save there) and stays focusable so it can be read.
- No animation is added; the focus ring and the card growth are those of
  [focus_style.dart](keyboard-navigation.md), which follow the system setting to disable animations.

## Tests

`test/sources_page_test.dart`, with the fake client of `test/fake_client.dart`. The folder picker,
its content type dialog and the list of sources also pass `expectReadableFocus`
([accessibility.md](accessibility.md#checked-by-the-tests)):

- the folder picker and the content type: from the empty library, the keys only add a local folder,
  with the content chosen, and the movies are read again;
- Back leaves the picker without adding anything;
- an unreadable folder is written out and the folder shown stays;
- a refusal by the daemon keeps the picker and says why;
- the list shows the kind, the last scan and the scan progress, asked again while it runs;
- the removal confirmation has the focus on Cancel, and Back returns to the « Sources » row; the
  « Remove » button is named after its source;
- a removal refused by the daemon is written out.

`test/daemon_client_test.dart` checks the new calls against a fake HTTP adapter and the 422 reason.
