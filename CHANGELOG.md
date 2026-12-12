# Changelog

All notable changes are listed here, newest first. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and versions follow
[Semantic Versioning](https://semver.org/).

## [Unreleased]

## [0.4.0] - 2026-12-10

Sprint 4: the phone as a remote (discovery, QR pairing, commands), network shares with stored logins,
audio tracks and subtitles, themes and the television theme, screen reader structure and built-in
speech, music tags, the extension package and its isolated runtime, installable packages, CI back on
GitHub Actions.

### Added

- mDNS: the TXT record carries `api=1` and a stable random `id` kept with the database; `GET /health`
  returns them as `api_version` and `daemon_id`; the goodbye is now really sent when the daemon stops.
- Commands from the phone: `POST /player/stop`, `/seek`, `/volume`, `/audio-track`, `/subtitles` and
  `POST /remote/key`, open to the local token and to paired phones, refused with `409` and a stable code
  (`player_not_connected`, `nothing_playing`, `volume_unknown`). The desktop app obeys a key from the
  phone as its keyboard key, announces each command and reports its tracks. Control API reference in
  `docs/daemon/control-api.md`.
- Android app foundations: one session and typed errors for every call, the remote shell with its
  tabs, the DVL phone theme with bundled fonts and 48 dp buttons. Pairing by scanning the QR code
  (offline scanner), and reconnection at launch to the last media center, found by its id even when
  its address changed; a new address is shown before any token is sent.
- Network sources: ADR 0009 picks WebDAV as the only network protocol; `POST /sources/check` tests a
  share (login refused, unreachable, not a share) and `POST /sources` saves only a share that answers;
  a share form in the desktop app with « Test the connection »; user guide page for network shares.
- Share logins encrypted in the database (Fernet, key in `secret.key` next to it, ADR 0008), so a share
  keeps working after a restart; leak tests search the database, logs and answers for the login.
- Demo network share in a container (`daemon/compose.yaml`, read-only, behind a login) and the
  integration tests run against it in CI.
- Audio tracks and subtitles in the player: the « Subtitles and audio » panel (audio description
  marked), subtitle files next to a video linked by the daemon (`GET /media/{id}/subtitles`), and a
  « Subtitles » settings tab (size, colour, background, delay) saved per profile.
- Themes as data, switched at once and saved per profile (`GET` and `PATCH /profiles/{id}/settings`):
  Veillée by default and the Repère high-contrast theme, each checked for contrast when loaded.
- Television theme: Fraunces and Atkinson Hyperlegible Next bundled, the 1920 × 1080 canvas scaled to
  the screen, colours, focus ring and durations from the theme, the DVL logo in the menu; a protocol to
  check it on a TV from 3 m.
- Screen reader structure: every focusable element has a label, a role and a state, checked by a test
  on every screen; headings, positions in lists and dialog names fixed. Built-in speech is a device
  setting in a new « Accessibility » tab, reads the focus and the announcements, with an English voice.
- Music: the daemon reads the tags of audio files (title, artists, album, numbers, year, genre,
  duration, front cover), over WebDAV with `Range` reads too, completed from the folder names, and
  stores artists, albums and tracks.
- Extensions: the package format (`.dvlx`, `manifest.json` with its JSON Schema and developer guide)
  and a validator that refuses a bad or malicious package before anything is written; extensions run
  in a pinned Deno with only their declared permissions, talk JSON-RPC 2.0, and are installed, stopped
  and removed without restarting the daemon.
- Packages on every merge into `main` (ADR 0007): a `.deb`, a Windows installer and an Android APK,
  each with a smoke check; install guide in `docs/user/install.md`.
- December follow-up: demo script, setup checklist and the feedback record; `USE_OF_AI.md`.

### Changed

- The interface language is English, and the built-in speech asks for an English voice.
- The player overlay: « Leave playback » at the top left, the playback buttons, the volume, then
  « Subtitles and audio » on the bottom row.
- The pull request checks went to Travis CI while the Actions minutes were used up, then back to
  GitHub Actions once the repository was made public; `LICENSE` says the source is published for
  reading, every right reserved.

### Fixed

- A daemon the desktop app did not start was reported as stopped after one missed health check: the
  app now waits for three in a row.
- The desktop app killed its daemon without letting it stop: it now closes the daemon's input first,
  so the daemon stops cleanly.

## [0.3.0] - 2026-12-01

Sprint 3: catalogue and metadata, user profiles, playback resume, home screen and browsing, keyboard
player controls, QR pairing, daemon lifecycle, extension architecture.

### Added

- File name recognition: an ordered table of rules, one example each (SxxEyy with multi-episodes and
  specials, NxNN, the episode word, a number in a season folder, absolute numbers, the year, the
  title), release tags cut without eating titles, and the files no rule knows flagged « to review »;
  65 hard cases in the tests. Movies, series, seasons and episodes are stored in a catalogue and
  listed by `GET /movies`, `/series`, `/seasons/{id}/episodes` and `/media?to_review=true`, paginated
  as in ADR 0003; every error answers `{"detail", "code"}`.
- TMDB enrichment after each index run: synopsis, runtime, genres, main cast, rating, age rating and
  image references of movies and series, one call per season for the episodes, asked once per title
  and never again once found or not found; `MEDIAD_TMDB_LANGUAGE` setting; the metadata and the TMDB
  attribution in the catalogue answers.
- Local image cache: posters and backdrops downloaded once in two sizes into `cache/images/` next to
  the database and served by `GET /images/{id}?size=thumb|large`; the catalogue answers carry their
  URLs; `MEDIAD_IMAGE_CACHE_MB` cap (500 MB by default) with eviction of the least recently used
  images; the library is browsed from the database and the cache when a provider fails or the network
  is off.
- Sources kept in SQLite, and a local folder as a source: `POST`, `GET` and `DELETE /sources`, a local
  walker that never follows a link out of its root, `GET /folders` for the folder picker, and the
  files of every source played through the same `GET /sources/{id}/stream` route. A Sources page in
  the desktop app adds a folder or a WebDAV share with the keyboard only, and removes one.
- Real-time events on `/ws/events` for every authenticated client: a snapshot of the state on
  connection, then the player, playback, volume and queue events of ADR 0003, numbered by `seq`; a
  client that does not read is dropped without blocking the others. The player reports what starts,
  pauses, resumes, stops, fails and its volume, and `GET /player` gives the same state as the snapshot.
- User profiles: the daemon stores them (always at least one, names unique whatever the case, an
  initial, the DVL icon or one of 12 Twemoji animal avatars) and keeps the active one for every
  client. The desktop app opens on « Who is watching? », adds, renames and deletes profiles there, and
  switches profile from the header; each profile keeps its own progress and rows.
- Playback position saved per profile: every 10 s while playing and on every pause or stop; watched
  from 90 % or at the end, no resume point under 30 s. Every movie and episode carries its `progress`,
  and `GET /continue-watching` lists what to resume. Starting an item that has a resume point offers
  « Resume » (focused) or « Start over », from the movie page, « Continue watching » and the episode
  rows; libmpv starts at the position, with no seek once it plays.
- App shell of the desktop app: the section menu on the left, the header with the clock and the
  profile, a key hint bar showing only the keys that work, and each section keeping its last focused
  element, also after the player.
- Home screen with its rows, among them « Continue watching » (with a progress bar and the time left
  spoken) and « Recently added », reloaded when the active profile changes.
- Movies and Series as poster grids read from the catalogue, loaded 50 at a time, with loading,
  indexing, empty and error states; each poster announced with its title, year and position.
- Detail page of a movie (backdrop, poster, facts written out, synopsis, cast and the TMDB notice) and
  of a series, scrollable with the remote; progress and watched badges, an icon with a word, on the
  posters and the episode rows.
- Desktop player controls driven by the keyboard: title, seek bar, back and forward 10 seconds,
  play/pause, volume and mute, each announced to the screen reader. They hide 5 s after the last key
  while the video plays, never with a screen reader on or animations turned off; the first key or
  Back brings them back or hides them.
- A clear message when a media cannot be played (unsupported or damaged file, missing file, share
  out of reach, refused token), with what to do and « Back to the library » focused; a media that
  ends goes back to the library.
- The desktop app reports playback on the player channel: the media that starts, its position, its
  pauses, its stop with the reason, errors and the volume, sent again after a reconnection.
- MP4, MKV and WebM playback checked on Windows with `apps/desktop/tool/format_check.dart`.
- Pairing with a QR code shown next to the one-time code (`mediad://pair?...`, same lifetime and single
  use, no token inside); a Settings screen with « Devices and remote » to pair a phone and revoke one;
  a revoked phone loses its open connections at once.
- Daemon lifecycle in the desktop app: the app opens at once on a startup sentence, shows a full-screen
  error that tells apart four failures (missing executable, early exit, no answer, refused token) with
  « Retry » and « Quit », and restarts a crashed daemon up to 3 times in a row with a new token.
- Demo library: a manifest of free movies, a series, music tracks and podcast feeds, each with its
  licence checked at its source and 12 hard file names; an install script
  (`daemon/scripts/install_demo_library.py`) that downloads them, checks each SHA-256, installs them
  under their planned names with a `LICENCES.md`, and has a `--reduced` version (286 MB) for CI and
  quick tests.
- ADR 0006 (accepted): extensions run in Deno with only the permissions they declare, talk JSON-RPC 2.0
  over stdio, and describe their home-screen widget as data; backed by Deno and WebAssembly isolation
  prototypes run on Windows and Linux (`prototypes/extension-isolation/`).
- Review guidelines (`REVIEW.md`).

### Changed

- The Movies and Series sections read the catalogue of the daemon instead of scanning every share,
  and Enter on a movie opens its page instead of playing at once.
- The « Paired phones » and « Pair a phone » buttons of the library screen moved to the Settings
  screen.
- The repository links point to the new owner (`Zarrock77/EPIKODI-DVL`).
- The daemon CI job stops after 15 minutes, and a test still running after 60 s prints the stack of
  every thread.

### Fixed

- `uv sync` failed on a fresh Windows machine once uv picked Python 3.15 (no pyyaml wheel yet): the
  daemon is pinned to Python 3.14.
- The daemon event tests could hang forever on the Windows runner (two event loops in one test
  client).
- The Windows desktop CI job could fail on a cut download of the `media_kit` archives: they are now
  fetched with retries, checked and cached.

## [0.2.0] - 2026-11-17

Sprint 2: daemon foundations, library indexing, generated API client, CI, keyboard navigation.

### Added

- Daemon foundations: `api`, `library`, `playback`, `profiles` and `extensions` packages, SQLite opened
  through numbered migrations (backup before migrating, a database newer than the code is refused),
  settings read once and checked, one readable log line per event.
- Library indexing: initial and incremental scan of a WebDAV source run in the background, with its
  progress at `GET /sources/{id}/index`; added, changed and missing files are tracked, and a renamed
  file is followed by a fingerprint so it keeps its playback progress.
- Dart client of the daemon API generated from the OpenAPI schema (`packages/api_client`), used by
  both apps, with one command to regenerate it and a CI check that it is up to date.
- Desktop keyboard navigation: one focus manager for the arrows, Enter and every Back key, focusable
  cards with a thick outline that does not rely on color, full-screen start, and their tests.
- Pre-commit hooks: ruff for the daemon, dart format and flutter analyze for the apps, gitleaks, and
  commit message checks (Conventional Commits, no AI co-author line).
- CI on every pull request (GitHub Actions): lint, daemon tests and executable on Linux and Windows,
  desktop analysis, tests and builds on Linux and Windows, mobile analysis, tests and debug APK,
  gitleaks over the whole history, and a status badge in the README.
- Documentation site (MkDocs, Material theme) built from `docs/`, with the user guide, technical, ADR
  and extensions sections, and a strict build that fails on a broken link or a page missing from the
  navigation, run by CI on every pull request that changes the documentation.
- Architecture overview (`docs/architecture.md`): the components, the six data flows (start and
  discovery, pairing, library, playback, remote control, extensions) and where each state lives.
- Dependabot: weekly update pull requests to `dev` for the daemon, both Flutter apps and the workflow
  actions.
- Design documentation: the DVL name and logo, moodboard, art direction, style guide, design tokens
  and the interface specification (`docs/design/`).
- Task issue template.

### Changed

- CI runs only the jobs of the parts a pull request changes.
- The README "Use of AI" section covers backlog drafting and all the ADRs, and every pull request now
  checks that it is up to date.

### Fixed

- The OpenAPI schema now requires a token, and the open `/docs` and `/redoc` pages are removed, so
  every route except `GET /health` and pairing is authenticated.
- The `Retry-After` of a blocked pairing address could say 301 seconds instead of 300 (float rounding,
  seen on Windows).

## [0.1.0] - 2026-10-28

First milestone (S0 prototype): the proof-of-concept checks of the brief.

### Added

- Daemon (FastAPI): WebDAV scan, file name recognition, TMDB lookup, HTTP `Range` streaming, player
  WebSocket channel with pause and resume commands, mDNS advertisement, local token and phone pairing
  (ADR 0004) with a SQLite device store, pairing locked per IP, logs without secrets, Docker image,
  PyInstaller build checked on Windows and Linux.
- Desktop app (Flutter): library, full-screen playback through `media_kit` with an overlay, starts the
  daemon itself, pairs and revokes phones.
- Mobile app (Flutter, Android): finds the daemon over mDNS or by a typed address, then pairs with it,
  and measures the phone to player latency of play and pause.
- S0 proofs of concept: 4K full-screen playback with an overlay (GPU rendering on Linux), focus
  announced by NVDA on Windows and by Orca or speech synthesis on Linux, seeking in an HTTP `Range`
  stream served by the daemon, mobile discovery checked on a real phone.
- Documentation: ADR 0001 to 0005 (stack, architecture, control API protocol, pairing and
  authentication, data storage and image cache), the S0 proof-of-concept report, the daemon entity
  diagrams and field dictionary, a getting-started guide, one folder per component in `docs/`.
- Repository files: contributing guide, license, code of conduct, issue and pull request templates,
  `.gitattributes` to normalize line endings.

### Changed

- The advertised service name is neutral instead of "EpiKodi".

### Fixed

- Daemon advertises the LAN address when bound to every interface.
- WebDAV walk stops at 20 folders deep, and WebDAV paths are handled correctly (audit findings).
- Release year guess ignores video resolutions such as `2160p`.
- Player token and orphan daemon issues found by the audit.

[Unreleased]: https://github.com/Zarrock77/EPIKODI-DVL/compare/v0.4.0...HEAD
[0.4.0]: https://github.com/Zarrock77/EPIKODI-DVL/compare/v0.3.0...v0.4.0
[0.3.0]: https://github.com/Zarrock77/EPIKODI-DVL/compare/v0.2.0...v0.3.0
[0.2.0]: https://github.com/Zarrock77/EPIKODI-DVL/compare/v0.1.0...v0.2.0
[0.1.0]: https://github.com/Zarrock77/EPIKODI-DVL/releases/tag/v0.1.0
