# Changelog

All notable changes are listed here, newest first. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and versions follow
[Semantic Versioning](https://semver.org/).

## [Unreleased]

### Added

- ADR 0006 (accepted): extensions run in Deno with only the permissions they declare, talk JSON-RPC 2.0
  over stdio, and describe their home-screen widget as data; backed by Deno and WebAssembly isolation
  prototypes run on Windows and Linux (`prototypes/extension-isolation/`).
- Demo library install script (`daemon/scripts/install_demo_library.py`): downloads the free media of
  the manifest, checks each SHA-256, installs them under their planned names with a `LICENCES.md`,
  skips what is already installed, and has a `--reduced` version (286 MB) for CI and quick tests.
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
- Local image cache: posters and backdrops downloaded once in two sizes into `cache/images/` next to
  the database and served by `GET /images/{id}?size=thumb|large`; the catalogue answers carry their
  URLs; `MEDIAD_IMAGE_CACHE_MB` cap (500 MB by default) with eviction of the least recently used
  images; the library is browsed from the database and the cache when a provider fails or the network
  is off.

## [0.2.0] - 2026-11-17

Sprint 2: daemon foundations, library indexing, generated API client, CI, keyboard navigation.

### Added

- TMDB enrichment after each index run: synopsis, runtime, genres, main cast, rating, age rating and
  image references of movies and series, one call per season for the episodes, asked once per title
  and never again once found or not found; `MEDIAD_TMDB_LANGUAGE` setting; the metadata and the TMDB
  attribution in the catalogue answers.
- Real-time events on `/ws/events` for every authenticated client: a snapshot of the state on
  connection, then the player, playback, volume and queue events of ADR 0003, numbered by `seq`; a
  client that does not read is dropped without blocking the others. The player reports what starts,
  pauses, resumes, stops, fails and its volume, and `GET /player` gives the same state as the snapshot.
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

[Unreleased]: https://github.com/Zarrock77/EPIKODI-DVL/compare/v0.2.0...HEAD
[0.2.0]: https://github.com/Zarrock77/EPIKODI-DVL/compare/v0.1.0...v0.2.0
[0.1.0]: https://github.com/Zarrock77/EPIKODI-DVL/releases/tag/v0.1.0
