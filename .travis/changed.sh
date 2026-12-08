#!/usr/bin/env bash
# Usage: .travis/changed.sh <daemon|desktop|mobile|docs>
# Exits 0 when the part must be checked, 1 when this pull request does not change it, 2 when it
# cannot tell (then the job fails rather than skipping a check).
# Pushes to dev and main check every part. Documented in docs/ci/pipeline.md.
set -euo pipefail

[ "${TRAVIS_PULL_REQUEST:-false}" = false ] && exit 0

case $1 in
  daemon) parts='^(daemon/|packages/api_client/)' ;;
  desktop) parts='^(apps/desktop/|packages/api_client/)' ;;
  mobile) parts='^(apps/mobile/|packages/api_client/)' ;;
  docs) parts='^(docs/|mkdocs\.yml$)' ;;
  *) echo "unknown part: $1" >&2; exit 2 ;;
esac
# A change of the CI itself checks every part.
pattern="$parts|^(\.travis\.yml$|\.travis/)"

# TRAVIS_BRANCH is the base branch of the pull request; HEAD is the merge commit Travis builds.
git fetch --quiet origin "+refs/heads/$TRAVIS_BRANCH:refs/remotes/origin/$TRAVIS_BRANCH" || exit 2
files=$(git diff --name-only "origin/$TRAVIS_BRANCH...HEAD") || exit 2
grep -Eq "$pattern" <<< "$files"
