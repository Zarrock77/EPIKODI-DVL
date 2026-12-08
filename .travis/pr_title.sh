#!/usr/bin/env bash
# Fails when the title of the pull request is not a Conventional Commit: it becomes the commit of the
# squash merge into dev. Travis does not give the title, so it is read from the GitHub API with the
# GITHUB_TOKEN variable of the Travis settings (docs/ci/pipeline.md).
set -euo pipefail

[ "${TRAVIS_PULL_REQUEST:-false}" = false ] && exit 0
if [ -z "${GITHUB_TOKEN:-}" ]; then
  echo "GITHUB_TOKEN is not set in the Travis settings of the repository (docs/ci/pipeline.md)." >&2
  exit 1
fi
title=$(curl --fail --silent --show-error \
  --header "Authorization: Bearer $GITHUB_TOKEN" \
  --header "Accept: application/vnd.github+json" \
  "https://api.github.com/repos/$TRAVIS_REPO_SLUG/pulls/$TRAVIS_PULL_REQUEST" |
  python3 -c 'import json, sys; print(json.load(sys.stdin)["title"])')
if ! grep -Eq '^(feat|fix|docs|test|refactor|chore|ci|build|perf)(\([a-z-]+\))?!?: .+' <<< "$title"; then
  echo "The title '$title' is not '<type>(<scope>): <what it does>' (see CONTRIBUTING.md)." >&2
  exit 1
fi
echo "Pull request title: $title"
