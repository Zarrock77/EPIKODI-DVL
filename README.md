# Living-room media center (product name TBD)

A living-room media center (library, playback, extensions, themes) that can be controlled from a
mobile app acting as a remote control.

> The project is at the S0 prototype stage. The pieces below work on their own; the product is not
> usable yet (no authentication, no persistence, no extensions). See [Status](#status).

## Architecture

```
Daemon (Python, FastAPI)  <-- HTTP + WebSocket -->  Desktop app (Flutter): UI + media_kit player
                                                \--> Mobile app (Flutter): remote control
```

- **`daemon/`**: the single authority. Scans WebDAV shares, recognizes file names, looks titles up on
  TMDB, relays play commands to the player, advertises itself over mDNS.
- **`apps/desktop/`**: lists the library and plays it full screen through libmpv (`media_kit`). Starts
  the daemon if it is not running.
- **`apps/mobile/`**: Android app that discovers the daemon over mDNS and checks it is alive.

Decisions are in [`docs/adr/`](docs/adr/).

## Run it (Windows, from the repository root)

Requirements: [uv](https://docs.astral.sh/uv/) and [Flutter](https://docs.flutter.dev/get-started/install).
Optional: Docker, Android Studio (for the mobile app).

```bash
# 1. A fake WebDAV library (empty files with realistic names), served on http://127.0.0.1:8080/media
cd daemon && uv sync && uv run python scripts/demo_webdav.py

# 2. In another terminal, the desktop app (it starts the daemon itself)
cd apps/desktop && flutter run -d windows
```

In the app, add the source `http://127.0.0.1:8080/media` and scan it. The demo files are empty: to
see a video play, put a real one (a legally free film) in `daemon/media-demo/Films/`. Metadata from
TMDB needs a free token, see [`daemon/README.md`](daemon/README.md).

Tests:

```bash
cd daemon && uv run pytest
cd apps/desktop && flutter test
cd apps/mobile && flutter test
```

The daemon also runs in a container (`docker build -t mediad daemon`), and the mobile app is started
with `flutter run` from `apps/mobile` on an Android phone on the same Wi-Fi as the daemon. Details,
settings and limits are in the component docs below.

## Status

| S0 criterion | State |
|---|---|
| `media_kit` plays a video full screen with an overlay | Works (1080p checked; 4K not checked) |
| A screen reader announces the focus in a list | Not checked (`Semantics` are set) |
| The desktop app launches the daemon, connects and starts playback | Works |
| The mobile app discovers the daemon over mDNS | Works (Samsung Galaxy S8, same Wi-Fi: found, `/health` answers ok) |
| The daemon can be packaged on both operating systems | Windows only (`daemon/scripts/build_exe.py`) |

Known gaps against the architecture: sources and paired devices kept in memory, plain HTTP, playback goes
straight to the WebDAV share, no generated API client. Each is noted as a `shortcut:` in the code.

## Documentation

- [Project context and conventions](CLAUDE.md)
- [Architecture decision records (ADR)](docs/adr/)
- [Daemon](docs/daemon.md), [desktop app](docs/desktop.md), [mobile app](docs/mobile.md)

## AI usage

Declaration required by the project brief, to be kept up to date throughout the project.

| Tool | Usage |
|---|---|
| Claude Code | Analysis of the brief, drafting of the ADRs and of `CLAUDE.md`, and writing of the S0 prototype code, tests and component docs, with sub-agents for independent parts (all reviewed by the group) |
