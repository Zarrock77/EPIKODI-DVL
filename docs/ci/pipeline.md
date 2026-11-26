# CI pipeline

Part of the [code quality and CI documentation](README.md).

The workflow `.github/workflows/ci.yml` (GitHub Actions) runs on every pull request, on every push
to `dev` and `main`, and by hand (*Actions*, *CI*, *Run workflow*). A newer push to a pull request
cancels the run in progress. Status: the badge at the top of the [README](https://github.com/comelemasnedechermont/EPIKODI-DVL/blob/dev/README.md).

## Which jobs run

On a pull request, the job *Changed parts* (`dorny/paths-filter`) compares the files changed with
the base branch, and each part runs only when something in it changed. Lint and Secrets always run.

| The pull request changes | Jobs that run |
|---|---|
| `daemon/` | Daemon, API client is up to date |
| `apps/desktop/` | Desktop app |
| `apps/mobile/` | Mobile app |
| `docs/` or `mkdocs.yml` | Documentation site |
| `packages/api_client/` | Daemon, API client is up to date, Desktop app, Mobile app |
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
| API client is up to date | Ubuntu | Regenerates `packages/api_client` with `scripts/generate_api_client.py` and fails if a file differs from what is committed (see [API client](../daemon/api-client.md)) |
| Desktop app | Ubuntu, Windows | Ubuntu: `flutter analyze`, `flutter test`, `flutter build linux --release`. Windows: `flutter build windows --release` |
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
downloads libmpv.

## Reproduce a job locally

From the folder of the part, the same commands as the table above. The lint job is
`pre-commit run --from-ref origin/dev --to-ref HEAD` from the root, and the documentation job the
`build` command of [the documentation](../README.md), from the root.

## Known limits

- shortcut: the extensions have no job yet, because `extensions/` has no code; add one with the
  first extension.
- shortcut: the builds are thrown away; the installable packages produced on each merge are a
  separate story.
- shortcut: `dorny/paths-filter` is a third-party action on its moving `v3` tag; pin it to a commit
  if the supply chain becomes a concern.
- A part only reacts to its own folder and to `packages/api_client/`: a change elsewhere that
  affects it (a root tool version, for example) does not run its job until the next push to `dev`.
- The lint job only checks the changed files (see [pre-commit](pre-commit.md)), so `ruff check .`
  over the whole daemon still reports the issues of files nobody touched yet.
- macOS and iOS are not built (out of scope).
