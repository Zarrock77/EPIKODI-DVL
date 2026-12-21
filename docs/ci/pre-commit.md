# Pre-commit hooks

Part of the [code quality and CI documentation](README.md).

## Install (once per clone)

Requirements: `uv` and Flutter, as in [getting started](../getting-started.md). From the repository
root:

```
uv tool install pre-commit
pre-commit install
```

`pre-commit install` sets up both the `pre-commit` and the `commit-msg` hooks. The first commit
downloads the hook environments (ruff, and Go to build gitleaks), which takes a few minutes.

## What runs

On the files of the commit only. A hook that fixes a file (ruff, dart format, end of file) stops the
commit: review the change, `git add` it and commit again.

| Hook | Files | Checks |
|---|---|---|
| File hygiene (`pre-commit-hooks`) | all | merge markers, valid YAML (syntax only, `--unsafe`, for the `!!python/name` tag of `mkdocs.yml`) and TOML, files over 500 kB, final newline, trailing spaces |
| `ruff-check`, `ruff-format` | `daemon/` | lint (pycodestyle, pyflakes, import order, bugbear, pyupgrade, simplify) with fixes, then formatting |
| `gitleaks` | all | secrets (API keys, tokens) in the staged changes |
| `dart format` | `*.dart` | formatting, at the default width of 80 columns |
| `flutter analyze` (desktop, mobile) | `apps/desktop/`, `apps/mobile/` | the analyzer and `flutter_lints` on the whole app touched |
| `conventional-pre-commit` | commit message | `<type>(<scope>): <title>` with a type of [CONTRIBUTING.md](https://github.com/Zarrock77/EPIKODI-DVL/blob/dev/CONTRIBUTING.md); merge commits pass |
| `no-ai-co-author` | commit message | no `Co-Authored-By` line naming an AI tool |

Ruff is configured in `daemon/pyproject.toml` at 120 columns, the width the daemon was written at.
The hook and `uv run ruff` use the same ruff version: update both together.

## Run by hand

- Every hook on the staged files: `pre-commit run`.
- On given files: `pre-commit run --files daemon/mediad/app.py`.
- On the changes of a branch: `pre-commit run --from-ref origin/dev --to-ref HEAD`.
- The daemon only, without pre-commit: `uv run ruff check .` and `uv run ruff format .` from
  `daemon/`.

## Known limits

- shortcut: the existing files were not reformatted in one go, to avoid conflicts with the branches
  in progress. A file is formatted the first time a commit touches it, so expect a formatting diff
  in that commit. Running `pre-commit run --all-files` once every branch is merged removes this.
- The Dart hooks use the Flutter SDK on the `PATH`; without it they fail with "executable not
  found". On Windows, `flutter pub get` in `apps/desktop` needs Developer Mode (plugin symlinks),
  otherwise `flutter analyze` reports missing `media_kit_video` imports.
- `git commit --no-verify` skips the hooks; the CI runs the same checks on the pull request.
