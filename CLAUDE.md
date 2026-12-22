# CLAUDE.md

School project: a living-room media center (inspired by Kodi) with a mobile remote-control app.
Group of 3, from 2026-10-19 to the end of January 2027. The repository is at the S0 prototype stage: see the README for the state of each criterion.

## Non-negotiable rules (from the project brief)

- **Product name**: **DVL** (see `docs/design/naming.md`). Never write "Kodi" or "Epitech" in the
  product, its interface, its logo or its packages. "EpiKodi" only names the brief.
- **Playback**: always through libmpv (`media_kit`). Never `<video>`, never the player of a browser
  or of a WebView.
- **Mobile**: native Flutter. No PWA, Ionic, Capacitor, Cordova or plain WebView.
- **Extensions**: system designed by the group. Do not reuse the extension mechanism of a browser or
  of a framework. An extension only gets the permissions it declares.
- **Legal content only**: royalty-free or freely licensed media, no piracy extension. External APIs
  (TMDB, MusicBrainz...) are used according to their terms, with attribution.
- **No secret** (API keys included) in the repository or in its history. Use `.env` (ignored) and a
  documented `.env.example`; CI secrets go in GitHub secrets.
- **Accessibility WCAG 2.2 AA**: handled in every PR, never as a last-minute batch (see below).

## Architecture

Detailed decisions are in `docs/adr/` (0001 stack, 0002 architecture).

```
Daemon (Python, FastAPI, SQLite)  <-- HTTP + WebSocket -->  Desktop app (Flutter): UI + media_kit player
                                                       \--> Mobile app (Flutter): remote control
```

- The **daemon** is the single authority: library, profiles, playback resume, extensions, API.
  It advertises itself over mDNS. Clients hold no durable business state.
- The **desktop app** is the player: it registers as such on a WebSocket channel, receives commands
  and reports the position. The **mobile app** has no player, it sends its commands to the daemon.
- The daemon provides a **playable URL** for each media item (local path, or an HTTP `Range`
  streaming route for network sources).
- Authentication: local token for the desktop app, pairing (code or QR) then a device token for the
  mobile app. Only `GET /health` and pairing are open.
- Extensions: child processes of the daemon, JSON-RPC, permissions checked on every call, timeout
  and quotas. A failing extension is stopped without stopping the daemon.
- **Contract**: the FastAPI OpenAPI schema is the source of truth. `packages/api_client` is
  **generated**, never edit it by hand.

## Structure

```
daemon/               FastAPI: library, auth, streaming, API, mDNS (extensions: to do)
apps/desktop/         Flutter: living-room UI + player
apps/mobile/          Flutter: remote control
packages/api_client/  Dart client generated from the OpenAPI schema (used by both apps)
extensions/           SDK and examples (the 3 delivered extensions: to do)
packaging/            Linux .deb and Windows installer scripts (built on every merge into main)
docs/                 MkDocs site (mkdocs.yml at the root): user guide, technical, ADRs, extension guide
```

## Commands

Each one has been run. Windows is the only platform checked.

```
# daemon (from daemon/)
uv sync
uv run pytest                          # tests, offline
uv run python scripts/install_demo_library.py --reduced   # free demo media in media-demo/ (drop --reduced: all)
uv run python scripts/demo_webdav.py   # WebDAV library on http://127.0.0.1:8080/media (empty files if not installed)
uv run python -m mediad                # starts the API; prints MEDIAD_LOCAL_TOKEN if it is not set
uv run python scripts/build_exe.py     # single executable (PyInstaller)
uv run python scripts/pack_extension.py ../extensions/examples/watched-today   # the .dvlx package of an extension
uv run python scripts/generate_api_client.py   # schema export + packages/api_client (needs dart)
docker build -t mediad daemon          # container (see daemon/README.md)

# desktop app (from apps/desktop/), it starts the daemon itself
flutter run -d windows
flutter analyze && flutter test

# mobile app (from apps/mobile/), a real Android phone on the same Wi-Fi
flutter run
flutter analyze && flutter test
flutter build apk --debug

# documentation site (from the root), strict: fails on a broken link or a page missing from nav
uvx --with mkdocs-material==9.7.7 mkdocs@1.6.1 build
uvx --with mkdocs-material==9.7.7 mkdocs@1.6.1 serve   # preview on http://127.0.0.1:8000

# hooks (from the root): ruff, dart format, flutter analyze, gitleaks, commit messages
uv tool install pre-commit && pre-commit install
pre-commit run --from-ref origin/dev --to-ref HEAD
```

CI: `.github/workflows/ci.yml` (GitHub Actions) runs these on every pull request, on Linux and
Windows, only for the parts it changes (daemon, desktop, mobile, documentation site), and every job
on pushes to `dev`/`main` (see `docs/ci/`).

Still to provide: one-command install, one-command tests for the whole repository. Do not invent a command:
check that it exists before quoting it.

## Conventions

- **Language**: all repository documents, code comments, commit messages and pull request texts are
  written in **English**.
- **Commits**: Conventional Commits. No `Co-Authored-By` line mentioning an AI; AI usage is declared
  in the README (tools and usages).
- **Branches**: protected `main`, integration on `dev`, one branch and one PR per user story to `dev`,
  reviewed before merge. Its sub-issues are commits on that branch, or, when several members share the
  story, one branch and one PR each into the story branch (see `CONTRIBUTING.md`).
  **Merge type**: PRs of a story (to `dev`) are **squashed**; PRs from
  `dev` to `main` use a **merge commit**, never a squash. Link the issues in the PR's Development box
  (`Closes #` does nothing toward `dev`). Details in `CONTRIBUTING.md`.
- **Reviews**: follow `REVIEW.md` (severity, checks specific to this repository, what to skip).
- **Tests**: calls to external APIs are always mocked, tests pass offline. Cover at least: file name
  recognition (with hard cases), incremental scan, playback resume, parental control, extension
  lifecycle, control API, and the logic + UI of the mobile app.
- **Accessibility in every PR**: set `Semantics` (role, name, state) on every interactive widget,
  visible keyboard focus, 4.5:1 contrast, no information conveyed by color alone, animations that can
  be disabled. Mobile: touch targets of at least 48 dp.
- **Offline mode**: the product stays usable without internet and when an external API is down.
- **Documentation in `docs/`**: every agent (the orchestrator and each sub-agent or worker) documents
  the code it writes or changes, in the same change. One folder per component under `docs/`
  (`docs/daemon/`, `docs/desktop/`, `docs/mobile/`...), each with a `README.md` (purpose, files,
  index of the pages) and one short page per subject: how it works, API or entry points,
  configuration, how to run and test it, accessibility, known limits (the `shortcut:` notes).
  Update the existing page, or add a page to the folder and list it in its `README.md` and in the
  `nav` of `mkdocs.yml`, instead of growing one long file. Link between pages rather than repeating;
  a file outside `docs/` is linked by its GitHub URL on `dev` (see `docs/README.md`). In English, no
  copy of the code.
- **Interface design**: any UI work follows `docs/design/ui-spec.md` (tokens in
  `docs/design/design-tokens.json`, default theme Veillée): colour roles instead of hex codes, the
  5 px focus ring 6 px away, the component measures and the accessibility rules listed there. Never
  invent a colour or a size.
- **No dead code** or orphan files. Linter and formatter run automatically (pre-commit or CI).

## Scope: reduction choices (capacity ~100 person-days for ~165 requested)

Apply unless the group decides otherwise: a single network protocol (WebDAV if SMB is a problem),
mobile on Android only, one full theme plus one color theme, one extension with a rich UI,
minimal podcasts and lyrics, no bonus.

## S0 prototype (success criteria)

1. `media_kit` plays a 4K video full screen with an overlay in Flutter.
2. Orca (or NVDA) announces the focus in a list, or built-in speech synthesis does.
3. The desktop app launches the daemon, connects to it and starts playback.
4. The mobile app discovers the daemon over mDNS.
5. The daemon can be packaged (PyInstaller or equivalent) on both operating systems.

If 1 or 2 durably fails: replace only the desktop client with Qt/QML + libmpv (ADR 0001).

## Do not

- Add a dependency for a few lines of code.
- Bypass the API from a client (no direct access to SQLite or to the library files).
- Commit media files: the demo library is downloaded by a script with the license of each item.
- Edit `packages/api_client` by hand.

## References

- Brief: `EpiKodi_FR.pdf` (12 pages). Defense: living-room demo driven from a phone, live extension
  installation, accessible walkthrough, questions about the code.
- Every member must be able to explain any part of the code (including AI-generated code).
