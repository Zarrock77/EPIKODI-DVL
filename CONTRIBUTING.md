# Contributing

This repository is private to the three members of the group. To run the project, start with
[`docs/getting-started.md`](docs/getting-started.md).

## Branches

- **`main`**: what is delivered (follow-up, defence). Protected: it only changes through a pull request
  from `dev`, at a milestone.
- **`dev`**: the integration branch. Every feature branch starts from it and goes back into it.
- **One branch per issue**, named `<type>/<issue number>-<short-slug>`, for example
  `feat/72-pair-a-phone` or `docs/31-poc-report`. The type is one of the commit types below.

```
git fetch origin
git switch -c feat/72-pair-a-phone origin/dev
```

Keep the branch up to date by merging `dev` into it (`git merge origin/dev`), not by rebasing a branch
someone else may have pulled. Never force-push `dev` or `main`.

## Commits

[Conventional Commits](https://www.conventionalcommits.org/), in English, one change per commit:

```
<type>(<scope>): <what the commit does, imperative, lower case>
```

- Types: `feat`, `fix`, `docs`, `test`, `refactor`, `chore`, `ci`, `build`, `perf`.
- Scopes: `daemon`, `desktop`, `mobile`, `extensions`, or none when the change spans several parts.
- The body says why, when the title is not enough.
- No `Co-Authored-By` line naming an AI tool. AI usage is declared in the README instead.

## Pull requests

- One pull request per issue, from the issue branch to `dev`, with `Closes #<number>` in the
  description so the issue closes on merge.
- At least one approving review from another member before merging.
- Merge with a **merge commit**, not a squash: the history of the branch stays readable in `dev`.
- Delete the branch once it is merged.

Before asking for a review, check the points of the
[pull request template](.github/pull_request_template.md):

```
cd daemon; uv run pytest
cd apps/desktop; flutter analyze; flutter test
cd apps/mobile; flutter analyze; flutter test
```

Tests run offline: calls to external APIs are always mocked.

## What every change carries

- **Documentation** of the code it adds or changes, in the same pull request, under the folder of its
  component (`docs/daemon/`, `docs/desktop/`, `docs/mobile/`...). See the rule in [`CLAUDE.md`](CLAUDE.md).
- **Accessibility** (WCAG 2.2 AA): `Semantics` on every interactive widget, visible keyboard focus,
  4.5:1 contrast, no information carried by color alone, touch targets of 48 dp on mobile.
- **No secret** in the repository: API keys and tokens go in `.env` (ignored), documented in
  `.env.example`.
- **No media file**: the demo library is downloaded by a script.
- A known limit left on purpose is written in the code as `shortcut: <the limit>, <when to upgrade>`.

## Issues

Use the templates (user story or bug). Every issue gets an `area:` label and a milestone. Tasks of a
user story are its sub-issues.
