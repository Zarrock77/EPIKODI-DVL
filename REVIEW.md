# Review guidelines

How a pull request is reviewed here. The project rules are in [CLAUDE.md](CLAUDE.md) and
[CONTRIBUTING.md](CONTRIBUTING.md) and apply as they are; this file only adds what is specific to a
review.

## Severity

- **Blocking**: a bug with the input or the steps that trigger it, a broken rule of `CLAUDE.md`, a red
  CI job on the last commit, a migration that fails or loses data on an existing database, a token or a
  secret that reaches a log, an error or a response, a test that passes without checking what it claims.
- **Should fix**: a race or an edge case with a likely trigger, new logic without a test, docs that no
  longer match the code. Merge once the author answered.
- **Nit**: at most three per review, in one comment. Never what the hooks already check (ruff,
  `dart format`, `flutter analyze`, commit messages, gitleaks).

Give the file and line, the concrete case that goes wrong, and a fix when there is one. Approve once
the change makes the code better, not when it is perfect.

## Where the findings go

- Every finding that points at a line is an inline review comment on that line of the head commit.
  One comment per **Blocking** or **Should fix** finding, labelled as such, with the concrete case
  and a fix when there is one.
- Nits stay in the single comment described above, anchored on the first line concerned.
- A finding outside the diff is anchored on the nearest changed line, and the comment says so.
- The review body only holds the verdict, a short summary, what was run and what was only read, and
  the findings that have no line.

## Proof

The author shows that the change works: the "How to check" steps, an honest "Not checked" section, CI
green on the last commit. The reviewer runs it only for an interface change or a risky one, or asks for
a demo, and says in the review what was run and what was only read.

## Do not review

- The generated Dart files under `packages/api_client/lib/`: only check that they were regenerated.
- `uv.lock` and `pubspec.lock`: only check that they follow the manifest.
- The content of images and SVG files: only their licence.

## Always check

- **Response shape**: when a field of a response becomes required or changes type, the tests and
  fixtures of both apps that build that response by hand still match it.
- **Migration number**: still free in `dev` and in the other open pull requests; the one merged second
  renumbers.
- **Write after an `await`**: the row is checked again (renamed, locked, deleted) before it is written.
- **Provider attribution**: still shown next to the data after a rename or a failed run.
- **Other open pull requests**: no conflict with those that touch the same files
  (`git merge-tree --write-tree --name-only origin/dev origin/<branch>`); the one merged second
  regenerates the API client.
