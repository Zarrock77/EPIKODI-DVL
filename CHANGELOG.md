# Changelog

All notable changes are listed here, newest first. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and versions follow
[Semantic Versioning](https://semver.org/). No version has been released yet.

## [Unreleased]

### Added

- Daemon (FastAPI): WebDAV scan, file name recognition, TMDB lookup, HTTP `Range` streaming, player
  WebSocket channel, mDNS advertisement, local token and phone pairing (ADR 0004), Docker image,
  PyInstaller build (Windows).
- Desktop app (Flutter): library, full-screen playback through `media_kit` with an overlay, starts the
  daemon itself, pairs and revokes phones.
- Mobile app (Flutter, Android): finds the daemon over mDNS or by a typed address, then pairs with it.
- Documentation: ADR 0001, 0002 and 0004, a getting-started guide, one folder per component in `docs/`.
- Repository files: contributing guide, license, code of conduct, issue and pull request templates.
