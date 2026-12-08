#!/usr/bin/env bash
# Usage, from apps/desktop after `flutter pub get`: ../../.travis/media_kit_archives.sh
# media_kit downloads libmpv and ANGLE from GitHub releases while CMake runs, once, without a retry:
# a download cut short fails the build (« Integrity check failed »). This script fetches them first
# with retries; the plugin then finds them with the right MD5 and downloads nothing. Used by the
# Windows desktop jobs of .travis.yml and .github/workflows/ci.yml (docs/ci/pipeline.md).
set -euo pipefail

# The names, URLs and MD5 sums are read from the plugin, so they follow its version.
cmake=windows/flutter/ephemeral/.plugin_symlinks/media_kit_libs_windows_video/windows/CMakeLists.txt
dir=build/windows/x64
mkdir -p "$dir"
value() { sed -n "s/^set($1 \"\(.*\)\")\r\?$/\1/p" "$cmake"; }
for archive in LIBMPV ANGLE; do
  name=$(value "$archive")
  url=$(value "${archive}_URL")
  url=${url//"\${$archive}"/$name}
  md5=$(value "${archive}_MD5")
  test -n "$name" -a -n "$url" -a -n "$md5"
  file="$dir/$name"
  if [ -f "$file" ] && [ "$(md5sum "$file" | cut -d' ' -f1)" = "$md5" ]; then
    echo "$name: from the cache"
    continue
  fi
  curl --fail --location --retry 5 --retry-all-errors --retry-delay 10 \
    --output "$file" "$url"
  echo "$md5  $file" | md5sum --check
done
