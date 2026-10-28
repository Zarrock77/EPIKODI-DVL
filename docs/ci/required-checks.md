# Required checks

Part of the [code quality and CI documentation](README.md).

A pull request into `main` (and into `dev`) can only be merged when the CI passes. Only an
administrator of the repository can set this, in *Settings*, *Branches* (or *Rules*, *Rulesets*):

1. Add a rule for `main`, then the same for `dev`.
2. Tick *Require status checks to pass before merging* and *Require branches to be up to date
   before merging*.
3. Search and add the check **`CI result`**. It is the only one to require: it fails as soon as one
   job fails, so new jobs are covered without changing the rule. It shows in the list once the
   workflow has run at least once.
4. Keep *Require a pull request before merging* with one approval, as in
   [CONTRIBUTING.md](../../CONTRIBUTING.md).

Renaming the `result` job or its `name: CI result` breaks the rule: update both together.

## Known limits

- Branch protection and rulesets on a private repository need a paid plan for a personal account
  (GitHub Pro) or GitHub Team for an organization. On the free plan the checks still run and show on
  each pull request, but merging is not blocked: the reviewer checks that `CI result` is green.
