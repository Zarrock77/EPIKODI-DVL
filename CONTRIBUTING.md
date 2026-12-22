# Contributing

This repository is public, but only the three members of the group contribute to it (see
[`LICENSE`](LICENSE)). To run the project, start with
[`docs/getting-started.md`](docs/getting-started.md).

## Branches

- **`main`**: what is delivered (follow-up, defence). Protected: it only changes through a pull request
  from `dev`, at a milestone.
- **`dev`**: the integration branch. Every feature branch starts from it and goes back into it.
- **One branch per user story** (or per standalone issue), named `<type>/<issue number>-<short-slug>`,
  for example `feat/72-pair-a-phone` or `docs/31-poc-report`. The type is one of the commit types
  below.
- **Sub-issues (tasks) of a story**:
  - One member alone on the story: one commit per sub-issue on the story branch, no branch of their own.
  - Two or more members: one branch per sub-issue, from the story branch, named as above with the
    number of the sub-issue (`feat/461-save-settings`). Its pull request goes **into the story
    branch**, is reviewed by another member and is merged there. Only the story branch goes to `dev`.
  - A story too large for one pull request is better split into two stories.

```
git fetch origin
git switch -c feat/72-pair-a-phone origin/dev
```

Keep the branch up to date by merging `dev` into it (`git merge origin/dev`), not by rebasing a branch
someone else may have pulled. Never force-push `dev` or `main`.

```mermaid
flowchart LR
  accTitle: Branches and merge types
  accDescr: A story branch starts from dev and goes back into it by a squashed pull request. dev goes into main by a merge commit, at a milestone.
  dev["dev<br/>integration"] -->|starts| story["story branch<br/>type/issue-slug"]
  story -->|"pull request, squash"| dev
  dev -->|"pull request, merge commit"| main["main<br/>delivered"]
```

## Commits

[Conventional Commits](https://www.conventionalcommits.org/), in English, one change per commit:

```
<type>(<scope>): <what the commit does, imperative, lower case>
```

- Types: `feat`, `fix`, `docs`, `test`, `refactor`, `chore`, `ci`, `build`, `perf`.
- Scopes: `daemon`, `desktop`, `mobile`, `extensions`, or none when the change spans several parts.
- The body says why, when the title is not enough.
- No `Co-Authored-By` line naming an AI tool. AI usage is declared in the
  [Use of AI](README.md#use-of-ai) section of the README instead, updated in the pull request that
  brings a new tool or a new kind of task.

Install the hooks once per clone (`uv tool install pre-commit`, then `pre-commit install`): they
format and lint the files of each commit and check its message. See
[`docs/ci/pre-commit.md`](docs/ci/pre-commit.md).

## Pull requests

- One pull request per user story, from the story branch to `dev`. Link the story and its sub-issues in the
  **Development** box of the pull request: `Closes #<number>` only works toward the default branch
  (`main`), so it neither links nor closes anything in a pull request to `dev`. Close the issues by
  hand once the pull request is merged.
- At least one approving review from another member before merging. Reviews follow
  [REVIEW.md](REVIEW.md).
- Pull requests of a story (to `dev`): **squash** the commits, one commit per story in `dev`.
- Pull requests from `dev` to `main`: **merge commit**, never a squash, so `main` keeps the commits
  of `dev`.
- Delete the branch once it is merged.

Before asking for a review, check the points of the
[pull request template](.github/pull_request_template.md):

```
cd daemon; uv run pytest
cd apps/desktop; flutter analyze; flutter test
cd apps/mobile; flutter analyze; flutter test
```

Tests run offline: calls to external APIs are always mocked.

The CI runs the same checks, plus the builds and a secret scan, on every pull request, but only the
jobs of the parts you changed (daemon, desktop, mobile): a pull request is merged only when its
**`CI result`** check is green, and a skipped job counts as passed. The daemon and the desktop app
are also built on Windows. See [`docs/ci/pipeline.md`](docs/ci/pipeline.md).

## Demo network share

To work on network sources without a NAS, `daemon/compose.yaml` serves the demo library read-only over
WebDAV behind a login. From `daemon/`: install the library
(`uv run python scripts/install_demo_library.py --reduced`), copy `.env.example` to `.env`, then
`docker compose up -d --wait`. Add `http://127.0.0.1:8080/media` as a WebDAV source in the desktop
app, with the `DEMO_SHARE_USER` and `DEMO_SHARE_PASSWORD` of `.env`. Stop it with `docker compose down`.
Details in [`docs/demo-library/share.md`](docs/demo-library/share.md).

## What every change carries

- **Documentation** of the code it adds or changes, in the same pull request, under the folder of its
  component (`docs/daemon/`, `docs/desktop/`, `docs/mobile/`...). See the rule in [`CLAUDE.md`](CLAUDE.md).
- **Accessibility** (WCAG 2.2 AA): `Semantics` on every interactive widget, visible keyboard focus,
  4.5:1 contrast, no information carried by color alone, touch targets of 48 dp on mobile.
- **No secret** in the repository: API keys and tokens go in `.env` (ignored), documented in
  `.env.example`.
- **No media file**: the demo library is downloaded by a script.
- **LF line endings** on every OS, set by `.gitattributes`: do not commit a file whose only change is
  its line endings.
- A known limit left on purpose is written in the code as `shortcut: <the limit>, <when to upgrade>`.

## Issues

Use the templates (user story, task or bug). Every issue gets an `area:` label and a milestone. Tasks of a
user story are its sub-issues: create them with "Create sub-issue" on the story, with the `area:` labels,
sprint and milestone of the story, and add the tasks that block them in the Relationships box ("Blocked by").
