#!/usr/bin/env bash
# gitleaks on the whole git history: the release binary, checked against its checksum.
set -euo pipefail

base=https://github.com/gitleaks/gitleaks/releases/download/v$GITLEAKS_VERSION
archive=gitleaks_${GITLEAKS_VERSION}_linux_x64.tar.gz
cd "$(mktemp -d)"
curl --fail --silent --show-error --location --remote-name "$base/$archive"
curl --fail --silent --show-error --location "$base/gitleaks_${GITLEAKS_VERSION}_checksums.txt" |
  grep " $archive\$" | sha256sum --check -
tar -xzf "$archive" gitleaks
./gitleaks git --redact --verbose "$TRAVIS_BUILD_DIR"
