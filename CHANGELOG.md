# Changelog

All notable changes are listed here, newest first. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and versions follow
[Semantic Versioning](https://semver.org/).

## [Unreleased]

### Added

- Real-time events on `/ws/events` for every authenticated client: a snapshot of the state on
  connection, then the player, playback, volume and queue events of ADR 0003, numbered by `seq`; a
  client that does not read is dropped without blocking the others. The player reports what starts,
  pauses, resumes, stops, fails and its volume, and `GET /player` gives the same state as the snapshot.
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

### Changed

- The README "Use of AI" section covers backlog drafting and all the ADRs, and every pull request now
  checks that it is up to date.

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

[Unreleased]: https://github.com/comelemasnedechermont/EPIKODI-DVL/compare/v0.1.0...HEAD
[0.1.0]: https://github.com/comelemasnedechermont/EPIKODI-DVL/releases/tag/v0.1.0
