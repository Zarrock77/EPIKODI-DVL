# Code quality and CI

## Purpose

Style and commit messages are checked by machines, so that reviews focus on substance. The same
checks run on a contributor's machine (pre-commit hooks) and on every pull request.

## Files

| File | Role |
|---|---|
| `.pre-commit-config.yaml` | The hooks: file hygiene, ruff, gitleaks, dart format, flutter analyze, commit messages |
| `daemon/pyproject.toml` | Ruff settings (`[tool.ruff]`), ruff pinned in the `dev` group |
| `daemon/uv.lock`, `apps/*/pubspec.lock` | Locked dependencies, committed |

## Pages

| Page | What is in it |
|---|---|
| [pre-commit.md](pre-commit.md) | Installing the hooks, what each one checks, running them by hand, known limits |
