# DVL, a living-room media center

[![CI](https://github.com/Zarrock77/EPIKODI-DVL/actions/workflows/ci.yml/badge.svg?branch=dev)](https://github.com/Zarrock77/EPIKODI-DVL/actions/workflows/ci.yml?query=branch%3Adev)

A living-room media center (library, playback, extensions, themes) that can be controlled from a
mobile app acting as a remote control.

> Release 0.3.0 (Sprint 3): library, playback with resume, profiles and pairing work on the desktop
> app; the phone does not drive it yet, and there are no themes, extensions or installable packages.
> See [Status](#status).

## Architecture

Both apps talk to the daemon over HTTP and WebSocket; they never talk to each other.

```mermaid
flowchart LR
  accTitle: Daemon and clients
  accDescr: The desktop app and the mobile app both talk to the daemon over HTTP and WebSocket.
  desktop["Desktop app (Flutter)<br/>UI + media_kit player"] <-->|HTTP + WebSocket| daemon["Daemon<br/>Python, FastAPI"]
  mobile["Mobile app (Flutter)<br/>remote control"] <-->|HTTP + WebSocket| daemon
```

- **`daemon/`**: the single authority. Scans WebDAV shares, recognizes file names, looks titles up on
  TMDB, relays play commands to the player, advertises itself over mDNS.
- **`apps/desktop/`**: lists the library and plays it full screen through libmpv (`media_kit`). Starts
  the daemon if it is not running.
- **`apps/mobile/`**: Android app that discovers the daemon over mDNS (or takes its address typed by hand when multicast is blocked, or on an emulator) and pairs with it.

The data flows between them are in the [architecture overview](docs/architecture.md); decisions are
in [`docs/adr/`](docs/adr/).

## Run it (Windows, from the repository root)

The step-by-step guide, with the phone and the emulator, the Android setup and a troubleshooting table, is
[`docs/getting-started.md`](docs/getting-started.md). The short version:

Requirements: [uv](https://docs.astral.sh/uv/) and [Flutter](https://docs.flutter.dev/get-started/install).
Optional: Docker, Android Studio (for the mobile app).

```bash
# 1. The free demo library (286 MB, drop --reduced for the full 2.9 GB), served on http://127.0.0.1:8080/media
cd daemon && uv sync && uv run python scripts/install_demo_library.py --reduced
uv run python scripts/demo_webdav.py

# 2. In another terminal, the desktop app (it starts the daemon itself)
cd apps/desktop && flutter run -d windows
```

In the app, add the source `http://127.0.0.1:8080/media` and scan it, then play a film. Without the
install step, the server serves empty files with realistic names instead, which list but do not play
([details](docs/demo-library/install.md)). Metadata from
TMDB needs a free token, see [`daemon/README.md`](daemon/README.md).

Tests:

```bash
cd daemon && uv run pytest
cd apps/desktop && flutter test
cd apps/mobile && flutter test
```

The daemon also runs in a container (`docker build -t mediad daemon`), and the mobile app is started
with `flutter run` from `apps/mobile` on an Android phone on the same Wi-Fi as the daemon. For a phone to
reach the daemon, set `MEDIAD_HOST=0.0.0.0` before starting the desktop app (the default is loopback only); on
an emulator, type `10.0.2.2:8000` in the app instead. Details, settings and limits are in the component docs below.

## Status

| S0 criterion | State |
|---|---|
| `media_kit` plays a video full screen with an overlay | Works (1080p checked; 4K not checked) |
| A screen reader announces the focus in a list | Works on Windows 10 with NVDA 2026.3, started before the app (`docs/desktop/screen-reader-check.md`); works on Linux with Orca 51.1 (Hyprland, Wayland) |
| The desktop app launches the daemon, connects and starts playback | Works |
| The mobile app discovers the daemon over mDNS | Works (Samsung Galaxy S8, same Wi-Fi: found, `/health` answers ok). Without discovery, the address can be typed by hand: pairing checked on the Android Studio emulator at `10.0.2.2:8000` (see `docs/mobile/discovery-and-pairing.md`) |
| The daemon can be packaged on both operating systems | Works on Windows 11 and Ubuntu 24.04 (WSL): the executable starts, creates its SQLite database and announces itself over mDNS (`daemon/README.md`) |

Known gaps against the architecture: the login of a WebDAV share kept in memory only (sources and paired devices are in
SQLite), plain HTTP, one player and its events in memory. Each is noted as a `shortcut:` in the code. What is done and
what is not, story by story, is in the [December follow-up](docs/december-follow-up.md#status-to-present-1-minute).

## Documentation

The [`docs/`](docs/README.md) folder is also a MkDocs site (user guide, technical, ADR, extensions):
see [`docs/README.md`](docs/README.md) to build or preview it.

- [Getting started](docs/getting-started.md)
- [Contributing](CONTRIBUTING.md): branches, commits, pull requests
- [Project context and conventions](CLAUDE.md)
- [Design: identity, style guide, interface specification](docs/design/README.md)
- [Architecture decision records (ADR)](docs/adr/)
- [Daemon](docs/daemon/README.md), [desktop app](docs/desktop/README.md), [mobile app](docs/mobile/README.md)

## Use of AI

Declaration required by the project brief, kept up to date throughout the project: a pull request that
uses a new AI tool, or an existing one for a new kind of task, updates this table (see the
[pull request template](.github/pull_request_template.md)). Commits carry no AI co-author line; the
declaration lives here instead.

The decisions are the group's: the stack, the architecture (the ADRs in [`docs/adr/`](docs/adr/)), the
scope, the backlog priorities and the rules in `CLAUDE.md` were decided by all of us. The tool below was
used for precisely defined tasks that we specified and could have done ourselves, to save time. We ran
and tested the result ourselves (playback on Windows, discovery and pairing on a real Android phone).

| Tool | Usage |
|---|---|
| Claude Code | Executes tasks defined by the group: first drafts of the daemon, desktop app and mobile app code, of their tests and of the component docs; writing the ADRs and `CLAUDE.md` down from our decisions; drafting the user stories and tasks of the backlog from our sprint planning; writing the design documents and the interface specification (`docs/design/`) from our Penpot mockup and our decisions; researching the free media of the demo library (checking each licence at its source, computing the checksums) from our criteria; code reviews and audits; checking a story on an Android emulator against the desktop app (screen reader included). Some independent parts were handed to sub-agents. |

Every member must be able to explain any part of the code, including the parts drafted by the tool.
What was delegated to the tool, what was not, and why: [`USE_OF_AI.md`](USE_OF_AI.md).

## License

The code can be read by anyone, but all rights are reserved: only the members of the group may use,
copy or modify it. See [`LICENSE`](LICENSE).
