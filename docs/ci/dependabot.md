# Dependabot

Part of the [code quality and CI documentation](README.md).

Dependabot is the GitHub bot that watches the dependencies. Once a week it opens pull requests to
`dev` that raise a version and update the lockfile, so the dependencies do not silently age. Its
configuration is `.github/dependabot.yml`.

## What is watched

| Part | Ecosystem | Files | Title of its pull requests | Label |
|---|---|---|---|---|
| Daemon | `uv` | `daemon/pyproject.toml`, `daemon/uv.lock` | `build(daemon): bump ...` | `area:daemon` |
| Desktop app | `pub` | `apps/desktop/pubspec.yaml`, `pubspec.lock` | `build(desktop): bump ...` | `area:desktop` |
| Mobile app | `pub` | `apps/mobile/pubspec.yaml`, `pubspec.lock` | `build(mobile): bump ...` | `area:mobile` |
| CI | `github-actions` | the `uses:` lines of `.github/workflows/` | `ci: bump ...` | `area:ci` |

The daemon uses the `uv` ecosystem, not `pip`: only `uv` updates `uv.lock`, which the CI checks with
`uv sync --locked`. `packages/api_client` is not watched, because it is
[generated](../daemon/api-client.md) and never edited by hand.

## When and how

- Every Monday at 07:00, Paris time, each part is checked against the `dev` branch.
- The minor and patch updates of a part come together in one pull request (the `minor-and-patch`
  group). A major update comes alone, since it may need code changes: read its changelog.
- The titles are Conventional Commits with the scopes of
  [CONTRIBUTING.md](https://github.com/comelemasnedechermont/EPIKODI-DVL/blob/dev/CONTRIBUTING.md),
  so they pass the title check of the [lint job](pipeline.md) and become the squash commit as they
  are.

## Review a Dependabot pull request

It is reviewed and squashed like any other pull request, without a linked issue. The
[CI](pipeline.md) runs the jobs of the part it changes; on these pull requests GitHub gives the
workflow a read-only token and no secrets, which the CI does not need.

Comments that drive it, written on its pull request:

- `@dependabot rebase`: rebase the branch on `dev` (after a conflict, for instance).
- `@dependabot recreate`: rebuild the pull request from scratch, dropping any commit pushed on it.
- `@dependabot ignore this major version`: no more pull requests for this major version.

## Repository settings

In *Settings*, *Advanced Security* (admin only):

| Setting | State | Why |
|---|---|---|
| Dependency graph | Enabled | Lists the dependencies; the alerts rely on it |
| Dependabot alerts | Enabled | Warns when a dependency has a known vulnerability |
| Dependabot security updates | Disabled | Its pull requests always target `main` and ignore the options of `dependabot.yml`, which breaks the [branch rules](https://github.com/comelemasnedechermont/EPIKODI-DVL/blob/dev/CONTRIBUTING.md) |

The version updates need no setting: committing `dependabot.yml` is enough. To check them, open
*Insights*, *Dependency graph*, *Dependabot*: each of the four entries shows its last run, its
errors and its logs, and *Check for updates* runs it at once.

## Known limits

- GitHub reads `dependabot.yml` on the default branch, `main`: the configuration takes effect at the
  first merge from `dev` to `main` that contains it, not when it reaches `dev`.
- shortcut: no automatic security update. An alert is fixed by the next weekly pull request, or by
  hand on a branch to `dev` when it cannot wait (*Check for updates* first).
- ruff is ignored: its version is pinned both in `daemon/uv.lock` and in `.pre-commit-config.yaml`
  (see [pre-commit](pre-commit.md)), and the two must change together, by hand. The other hook
  revisions are not watched either: `pre-commit autoupdate` updates them.
- The tool versions pinned in `ci.yml` and in [getting started](../getting-started.md) (Flutter, uv,
  MkDocs) are not dependencies: they are raised by hand.
- A daemon update that changes the OpenAPI schema (FastAPI or Pydantic, for instance) fails the job
  *API client is up to date*: regenerate the client on the Dependabot branch (see
  [API client](../daemon/api-client.md)) and push the result.
