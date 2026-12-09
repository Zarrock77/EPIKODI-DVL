# Code quality and CI

## Purpose

Style and commit messages are checked by machines, so that reviews focus on substance. The same
checks run on a contributor's machine (pre-commit hooks) and on every pull request (Travis CI),
which also tests and builds each part on Linux, builds the daemon and the desktop app on Windows and
scans the history for secrets; GitHub Actions keeps a copy of the Windows builds. A pull request or
a push only runs the jobs of the parts it changes (see [pipeline.md](pipeline.md)). Dependabot keeps the dependencies
up to date with weekly pull requests to `dev` (see [dependabot.md](dependabot.md)). Every merge into
`main` builds the installable packages (see [packaging.md](packaging.md)).

## Files

| File | Role |
|---|---|
| `.pre-commit-config.yaml` | The hooks: file hygiene, ruff, gitleaks, dart format, flutter analyze, commit messages |
| `.travis.yml`, `.travis/` | The Travis CI build of every pull request, and its scripts (part filter, pull request title, gitleaks, toolchains) |
| `.github/workflows/ci.yml` | The copy of the Windows builds on GitHub Actions, on pushes to `dev` and `main` and by hand |
| `.github/workflows/package.yml` | The packages built on every merge into `main` (see [packaging.md](packaging.md)) |
| `packaging/` | Scripts of the Linux `.deb` and of the Windows installer |
| `.github/dependabot.yml` | The dependencies Dependabot watches, and how it opens its pull requests |
| `.gitleaks.toml` | gitleaks rules: the defaults, and the placeholders allowed in the docs |
| `daemon/pyproject.toml` | Ruff settings (`[tool.ruff]`), ruff pinned in the `dev` group |
| `daemon/uv.lock`, `apps/*/pubspec.lock` | Locked dependencies, committed |

## Pages

| Page | What is in it |
|---|---|
| [pre-commit.md](pre-commit.md) | Installing the hooks, what each one checks, running them by hand, known limits |
| [pipeline.md](pipeline.md) | Travis CI and GitHub Actions, which jobs run, the CI jobs, pinned versions, the Travis CI settings, offline tests, reproducing a job, going back to Actions only, known limits |
| [packaging.md](packaging.md) | The *Packages* workflow, the layout of a package, building one locally, versioning, the clean-machine test and its results |
| [dependabot.md](dependabot.md) | What is watched, reviewing its pull requests, the repository settings, known limits |
