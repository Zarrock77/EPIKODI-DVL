#!/usr/bin/env bash
# Usage, from apps/desktop after `flutter pub get`: ../../.travis/media_kit_archives.sh
# media_kit downloads libmpv and ANGLE from GitHub releases while CMake runs, once, without a retry:
# a download cut short fails the build (« Integrity check failed »). This script fetches them first
# with retries; the plugin then finds them with the right MD5 and downloads nothing. Used by the
# Windows desktop jobs of .travis.yml, ci.yml and package.yml (docs/ci/pipeline.md).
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
  # Our own retries: the curl of the Travis CI Windows image (7.68) has no --retry-all-errors, and
  # a download cut short is only seen by its MD5.
  for attempt in 1 2 3 4 5 6; do
    if curl --fail --location --silent --show-error --output "$file" "$url" &&
      echo "$md5  $file" | md5sum --check --status; then
      echo "$name: downloaded"
      break
    fi
    if [ "$attempt" = 6 ]; then
      echo "$name: download failed 6 times ($url)" >&2
      exit 1
    fi
    sleep 10
  done
done
