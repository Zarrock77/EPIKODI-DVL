#!/usr/bin/env bash
# Usage: .travis/changed.sh <daemon|desktop|mobile|docs>
# Exits 0 when the part must be checked, 1 when the change does not touch it, 2 when a pull request
# cannot be compared (then the job fails rather than skipping a check).
# A pull request is compared with its base branch, a push to dev or main with the commits it brings
# (so auto cancellation stays off for pushes: a cancelled push would leave its commits unchecked).
# Documented in docs/ci/pipeline.md.
set -euo pipefail

case $1 in
  daemon) parts='^(daemon/|packages/api_client/)' ;;
  desktop) parts='^(apps/desktop/|packages/api_client/)' ;;
  mobile) parts='^(apps/mobile/|packages/api_client/)' ;;
  docs) parts='^(docs/|mkdocs\.yml$)' ;;
  *) echo "unknown part: $1" >&2; exit 2 ;;
esac
# A change of the CI itself checks every part.
pattern="$parts|^(\.travis\.yml$|\.travis/)"

# A build started by hand (api) or by a cron job checks every part.
case ${TRAVIS_EVENT_TYPE:-} in api | cron) exit 0 ;; esac

if [ "${TRAVIS_PULL_REQUEST:-false}" = false ]; then
  # A push. A range Git cannot read (the first push of a branch, a force push) checks every part.
  [ -n "${TRAVIS_COMMIT_RANGE:-}" ] || exit 0
  files=$(git diff --name-only "$TRAVIS_COMMIT_RANGE" 2>/dev/null) || exit 0
else
  # TRAVIS_BRANCH is the base branch of the pull request; HEAD is the merge commit Travis builds.
  git fetch --quiet origin "+refs/heads/$TRAVIS_BRANCH:refs/remotes/origin/$TRAVIS_BRANCH" || exit 2
  files=$(git diff --name-only "origin/$TRAVIS_BRANCH...HEAD") || exit 2
fi
grep -Eq "$pattern" <<< "$files"
