# Code quality and CI

## Purpose

Style and commit messages are checked by machines, so that reviews focus on substance. The same
checks run on a contributor's machine (pre-commit hooks) and on every pull request (GitHub Actions),
which also tests and builds each part, the daemon and the desktop app on Linux and on Windows, and
scans the history for secrets. A pull request only runs the jobs of the parts it changes (see
[pipeline.md](pipeline.md)). Dependabot keeps the dependencies
up to date with weekly pull requests to `dev` (see [dependabot.md](dependabot.md)). Every merge into
`main` builds the installable packages (see [packaging.md](packaging.md)).

## Files

| File | Role |
|---|---|
| `.pre-commit-config.yaml` | The hooks: file hygiene, ruff, gitleaks, dart format, flutter analyze, commit messages |
| `.github/workflows/ci.yml` | The CI workflow: every pull request, every push to `dev` and `main`, and by hand |
| `.github/scripts/` | Scripts shared by the workflows (the `media_kit` archives of the Windows builds) |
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
| [pipeline.md](pipeline.md) | Which jobs run, the CI jobs, pinned versions, the repository settings, offline tests, reproducing a job, known limits |
| [packaging.md](packaging.md) | The *Packages* workflow, the layout of a package, building one locally, versioning, the clean-machine test and its results |
| [dependabot.md](dependabot.md) | What is watched, reviewing its pull requests, the repository settings, known limits |
