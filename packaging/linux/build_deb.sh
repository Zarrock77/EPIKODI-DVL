#!/usr/bin/env bash
# Builds the DVL .deb (ADR 0007): the Flutter Linux bundle with mediad next to the app, in /opt/dvl.
# Usage: packaging/linux/build_deb.sh <version> <flutter bundle folder> <mediad executable> <output .deb>
set -euo pipefail
version=$1 bundle=$2 mediad=$3 out=$4
here=$(cd "$(dirname "$0")" && pwd)
logo=$here/../../docs/design/logo/png/icon-dark-256.png

pkg=$(mktemp -d)
chmod 755 "$pkg" # mktemp makes it 700, and it is the root folder of the package
trap 'rm -rf "$pkg"' EXIT
mkdir -p "$pkg/DEBIAN" "$pkg/opt/dvl" "$pkg/usr/bin" "$pkg/usr/share/applications" \
  "$pkg/usr/share/icons/hicolor/256x256/apps"
cp -r "$bundle/." "$pkg/opt/dvl/"
test -x "$pkg/opt/dvl/dvl" # the app executable (BINARY_NAME in apps/desktop/linux/CMakeLists.txt)
# DaemonLauncher looks for mediad in the folder of the app executable.
install -m 755 "$mediad" "$pkg/opt/dvl/mediad"
ln -s /opt/dvl/dvl "$pkg/usr/bin/dvl"
install -m 644 "$here/dev.mediacenter.dvl.desktop" "$pkg/usr/share/applications/"
install -m 644 "$logo" "$pkg/usr/share/icons/hicolor/256x256/apps/dev.mediacenter.dvl.png"

# libmpv is the system one (media_kit on Linux): libmpv2 is in Ubuntu 24.04 and Debian 12 and later.
cat > "$pkg/DEBIAN/control" <<CONTROL
Package: dvl
Version: $version
Architecture: amd64
Maintainer: DVL group <dvl@localhost>
Section: video
Priority: optional
Installed-Size: $(du -sk "$pkg" | cut -f1)
Depends: libgtk-3-0t64 | libgtk-3-0, libmpv2
Description: DVL media center
 Living-room media center for films, series and music, with its daemon (mediad) that the phone
 remote control connects to.
CONTROL
dpkg-deb --root-owner-group --build "$pkg" "$out"
