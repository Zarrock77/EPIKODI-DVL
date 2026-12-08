# CI pipeline

Part of the [code quality and CI documentation](README.md).

The checks are split between two services since December 2026, when the GitHub Actions minutes of
the month ran out ([#440](https://github.com/Zarrock77/EPIKODI-DVL/issues/440)):

- **Travis CI** (`.travis.yml`) runs every Linux check, on every pull request and on every push to
  `dev` and `main`. It is free for the private repository through the education offer of the GitHub
  Student Developer Pack.
- **GitHub Actions** (`.github/workflows/ci.yml`, *CI (Windows)*) builds the daemon and the desktop
  app on Windows, on every push to `dev` and `main` and by hand (*Actions*, *CI (Windows)*, *Run
  workflow*). The Windows image of Travis CI (Windows Server 1809, Visual Studio 2017 build tools)
  cannot build the Flutter desktop app, which needs Visual Studio 2019 or later. Status: the badge
  at the top of the [README](https://github.com/Zarrock77/EPIKODI-DVL/blob/dev/README.md).

A pull request is merged when its **Travis CI - Pull Request** check is green: that check covers
every job of the Travis build. The installable packages are still built by GitHub Actions
([packaging.md](packaging.md)).

## Which jobs run

On a pull request, each job first compares the files changed with the base branch
(`.travis/changed.sh`) and stops as passed when its part did not change. The checks job always runs.

| The pull request changes | Jobs that check something |
|---|---|
| `daemon/` | Daemon |
| `apps/desktop/` | Desktop app (Linux) |
| `apps/mobile/` | Mobile app |
| `docs/` or `mkdocs.yml` | Documentation site |
| `packages/api_client/` | Daemon, Desktop app (Linux), Mobile app |
| `.travis.yml` or `.travis/` | Every job |
| anything else (root README, hooks, `.gitleaks.toml`...) | Checks only |

When the comparison itself fails (the base branch cannot be fetched, for instance), the job fails
rather than skipping its part. Pushes to `dev` and `main` skip the comparison and run every job, so
the integration branches are always fully checked. The folders live in `.travis/changed.sh`: add one
there when a part gets its own job (the extensions, for instance).

## Jobs

| Job | Where | What it does |
|---|---|---|
| Checks (title, pre-commit, secrets) | Travis CI | Pull request title is a Conventional Commit (it becomes the squash commit); the [pre-commit hooks](pre-commit.md) on the files changed since the base branch; gitleaks on the whole git history, with the allowlist of `.gitleaks.toml` |
| Daemon | Travis CI | `uv sync --locked`, `uv run pytest` (stopped after 15 minutes), the single executable (`scripts/build_exe.py`); regenerates `packages/api_client` and fails if a file differs from what is committed (see [API client](../daemon/api-client.md)); then the integration tests against the [demo share](../demo-library/share.md), see below |
| Desktop app (Linux) | Travis CI | `flutter analyze`, `flutter test`, `flutter build linux --release` |
| Mobile app | Travis CI | `flutter analyze`, `flutter test`, `flutter build apk --debug` (Java 17; Gradle downloads the Android platform, build tools and NDK) |
| Documentation site | Travis CI | Strict MkDocs build of `docs/`: fails on a broken link, a page missing from `nav` or a `nav` entry without its file (see [documentation](../README.md)) |
| Daemon (Windows) | GitHub Actions | `uv sync --locked`, `uv run pytest`, the single executable; stopped after 15 minutes |
| Desktop app (Windows) | GitHub Actions | The [archives of `media_kit`](#the-media_kit-archives-on-windows), then `flutter build windows --release` |

Travis CI runs one job at a time, in the order of the table. Versions are pinned in `.travis.yml`
and `ci.yml`: Flutter 3.47.7 and uv 0.9.28 (the ones of [getting started](../getting-started.md)),
ruff through `daemon/uv.lock` and the hooks through `.pre-commit-config.yaml`, gitleaks 8.30.1 (the
release binary, checked against its checksum), MkDocs 1.6.1 and Material 9.7.7 (the ones of
[the documentation](../README.md)), the Android command-line tools 11076708. `uv sync --locked`
fails when `uv.lock` does not match `pyproject.toml`.

## Travis CI settings

Set once by an admin of the repository:

1. Sign in on [travis-ci.com](https://www.travis-ci.com/education/) with the GitHub account that owns
   the repository (education plan of the Student Developer Pack), and give the Travis CI GitHub App
   access to `EPIKODI-DVL`.
2. In the repository settings on Travis CI, add the variable `GITHUB_TOKEN`, hidden from the logs: a
   fine-grained GitHub token with read access to the pull requests of this repository only. The
   checks job reads the pull request title with it, as Travis does not give it.
3. In the same settings, turn on *Auto cancellation* for pull requests and branches, so that a newer
   push cancels the build in progress.
4. In the ruleset `protect-main` of the repository on GitHub (it covers `dev` and `main`), the
   rule *Require status checks to pass* asks for **Travis CI - Pull Request**.

## Offline tests

The tests never call an external API: TMDB and failures use mocked HTTP transports, WebDAV a local
server on the loopback interface, the Flutter apps fakes and `MockClient`. The jobs need the network
only to install the toolchains and the dependencies, and for the Windows desktop build, which
downloads libmpv. The demo share pulls the `python:3.12-slim` image and installs wsgidav into it.

The daemon job writes a few small generated files at names of the demo manifest (no demo media is
downloaded), starts the share with `docker compose up --wait --build` on them, and runs
`uv run pytest -m integration` with the share variables set. It prints the share logs when it
fails. No password of the demo share is in the repository: the job draws a random one
(`openssl rand`) into `DEMO_SHARE_PASSWORD`; the user name is in the `env` of the job. The tests
read the login from `MEDIAD_TEST_SHARE_USER` and `MEDIAD_TEST_SHARE_PASSWORD`, never from their
code. `pytest -m integration` fails when `MEDIAD_TEST_SHARE_URL` is missing, so the job cannot pass
with every test skipped.

## The `media_kit` archives on Windows

`media_kit_libs_windows_video` downloads two archives from GitHub releases while CMake configures
the Windows build: libmpv (`mpv-dev-x86_64-….7z`) and ANGLE (`ANGLE.7z`), into
`apps/desktop/build/windows/x64/`. It downloads each one once, without a retry, and stops the build
when its MD5 is wrong (« Integrity check failed, please try to re-build project again »): a download
cut short on the runner was enough to fail the job, while the files on GitHub are intact.

So the Windows desktop job fetches them itself before the build: it reads their names, URLs and MD5
sums from the plugin's `CMakeLists.txt` (they follow its version), downloads them with `curl`
(5 retries, 10 s apart), checks their MD5, and keeps them in the Actions cache, keyed on
`apps/desktop/pubspec.lock`. The plugin then finds them with the right MD5 and downloads nothing. A
new plugin version changes the lock file, so new archives are fetched and cached.

## Reproduce a job locally

From the folder of the part, the same commands as the table above. The lint step is
`pre-commit run --from-ref origin/dev --to-ref HEAD` from the root, and the documentation job the
`build` command of [the documentation](../README.md), from the root.

## Go back to GitHub Actions only

Revert the squash commit of [#440](https://github.com/Zarrock77/EPIKODI-DVL/issues/440) on `dev`:
`ci.yml` gets its Linux jobs and its *CI result* check back, and `.travis.yml` goes away. Then
require *CI result* instead of *Travis CI - Pull Request* in the ruleset `protect-main`, and remove the repository
from Travis CI.

## Known limits

- shortcut: the Windows builds are not checked on pull requests until the Actions minutes come back
  (each month); build on Windows locally before asking for a review ([CONTRIBUTING.md](https://github.com/Zarrock77/EPIKODI-DVL/blob/dev/CONTRIBUTING.md)).
- Travis CI runs one job at a time and installs the toolchains in every job: a pull request that
  changes every part takes longer than it did on GitHub Actions.
- The education plan of the owner account is valid until 2026-12-25: renew it on Travis CI, or
  go back to GitHub Actions only once its minutes are back (see above).
- The `GITHUB_TOKEN` of the Travis settings expires on 2027-01-07; a new one is made the same way
  (step 2 of the settings).
- No Travis CI badge in the README: the repository is private, so the badge URL would need a token.
- The title check runs when the build starts: a title edited afterwards is only checked by the next
  push.
- shortcut: the extensions have no job yet, because `extensions/` has no code; add one with the
  first extension.
- The builds of the CI are thrown away: the installable packages are built by the separate
  *Packages* workflow on every merge into `main` ([packaging.md](packaging.md)). It runs on GitHub
  Actions too, so it waits for the minutes of the next month like the Windows builds.
- A part only reacts to its own folder and to `packages/api_client/`: a change elsewhere that
  affects it (a root tool version, for example) does not run its job until the next push to `dev`.
- The lint step only checks the changed files (see [pre-commit](pre-commit.md)), so `ruff check .`
  over the whole daemon still reports the issues of files nobody touched yet.
- macOS and iOS are not built (out of scope).
