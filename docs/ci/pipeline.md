# CI pipeline

Part of the [code quality and CI documentation](README.md).

The workflow `.github/workflows/ci.yml` (GitHub Actions) runs on every pull request, on every push
to `dev` and `main`, and by hand (*Actions*, *CI*, *Run workflow*). A newer push to a pull request
cancels the run in progress. Status: the badge at the top of the [README](https://github.com/Zarrock77/EPIKODI-DVL/blob/dev/README.md).

## Which jobs run

On a pull request, the job *Changed parts* (`dorny/paths-filter`) compares the files changed with
the base branch, and each part runs only when something in it changed. Lint and Secrets always run.

| The pull request changes | Jobs that run |
|---|---|
| `daemon/` | Daemon, Daemon against the demo share, API client is up to date |
| `apps/desktop/` | Desktop app |
| `apps/mobile/` | Mobile app |
| `docs/` or `mkdocs.yml` | Documentation site |
| `packages/api_client/` | Daemon, Daemon against the demo share, API client is up to date, Desktop app, Mobile app |
| `.github/workflows/ci.yml` | Every job |
| anything else (root README, hooks, `.gitleaks.toml`...) | Lint and Secrets only |

A job skipped this way counts as passed for *CI result*. Pushes to `dev` and `main` and manual runs
skip the filter and run every job, so the integration branches are always fully checked.

The filters live in the `changes` job of `ci.yml`: add the folder there when a part gets its own job
(the extensions, for instance).

## Jobs

| Job | Runner | What it does |
|---|---|---|
| Changed parts | Ubuntu | Tells which parts the pull request changes (see above); the jobs below depend on it |
| Lint (pre-commit) | Ubuntu | Pull request title is a Conventional Commit (it becomes the squash commit); the [pre-commit hooks](pre-commit.md) on the files changed since the base branch |
| Daemon | Ubuntu, Windows | `uv sync --locked`, `uv run pytest`, then the single executable (`scripts/build_exe.py`); stopped after 15 minutes, as a hung test would otherwise run until GitHub's 6-hour limit |
| Daemon against the demo share | Ubuntu | Draws a random share password, writes a few small generated files at names of the demo manifest (no demo media is downloaded), starts the [demo share](../demo-library/share.md) with `docker compose up --wait --build` on them, runs `uv run pytest -m integration` with the share variables set, then stops it; prints the share logs on failure; stopped after 10 minutes (about 1 minute when it works) |
| API client is up to date | Ubuntu | Regenerates `packages/api_client` with `scripts/generate_api_client.py` and fails if a file differs from what is committed (see [API client](../daemon/api-client.md)) |
| Desktop app | Ubuntu, Windows | Ubuntu: `flutter analyze`, `flutter test`, `flutter build linux --release`. Windows: the [archives of `media_kit`](#the-media_kit-archives-on-windows), then `flutter build windows --release` |
| Mobile app | Ubuntu | `flutter analyze`, `flutter test`, `flutter build apk --debug` (Java 17) |
| Documentation site | Ubuntu | Strict MkDocs build of `docs/`: fails on a broken link, a page missing from `nav` or a `nav` entry without its file (see [documentation](../README.md)) |
| Secrets (gitleaks) | Ubuntu | gitleaks on the whole git history, with the allowlist of `.gitleaks.toml` |
| CI result | Ubuntu | Passes only when every job above passed or was skipped because its part did not change: the one check to look at before merging |

Versions are pinned in the workflow: Flutter 3.47.7 and uv 0.9.28 (the ones of
[getting started](../getting-started.md)), ruff through `daemon/uv.lock` and the hooks through
`.pre-commit-config.yaml`, gitleaks 8.30.1 (the release binary, checked against its checksum),
MkDocs 1.6.1 and Material 9.7.7 (the ones of [the documentation](../README.md)).
`uv sync --locked` fails when `uv.lock` does not match `pyproject.toml`.

## Offline tests

The tests never call an external API: TMDB and failures use mocked HTTP transports, WebDAV a local
server on the loopback interface, the Flutter apps fakes and `MockClient`. The jobs need the network
only to install the toolchains and the dependencies, and for the Windows desktop build, which
downloads libmpv. The demo share job also pulls the `python:3.12-slim` image and installs wsgidav into it.

No password of the demo share is in the repository: the first step of the job draws a random one
for the run (`openssl rand`), masks it in the logs and exports it as `DEMO_SHARE_PASSWORD`; the user
name is in the `env` of the job. The tests read the login from `MEDIAD_TEST_SHARE_USER` and
`MEDIAD_TEST_SHARE_PASSWORD`, never from their code. `pytest -m integration` fails when
`MEDIAD_TEST_SHARE_URL` is missing, so the job cannot pass with every test skipped.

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

From the folder of the part, the same commands as the table above. The lint job is
`pre-commit run --from-ref origin/dev --to-ref HEAD` from the root, and the documentation job the
`build` command of [the documentation](../README.md), from the root.

## Known limits

- shortcut: the extensions have no job yet, because `extensions/` has no code; add one with the
  first extension.
- The builds of this workflow are thrown away: the installable packages are built by the separate
  *Packages* workflow on every merge into `main` ([packaging.md](packaging.md)).
- shortcut: `dorny/paths-filter` is a third-party action on its moving `v3` tag; pin it to a commit
  if the supply chain becomes a concern.
- A part only reacts to its own folder and to `packages/api_client/`: a change elsewhere that
  affects it (a root tool version, for example) does not run its job until the next push to `dev`.
- The lint job only checks the changed files (see [pre-commit](pre-commit.md)), so `ruff check .`
  over the whole daemon still reports the issues of files nobody touched yet.
- macOS and iOS are not built (out of scope).
