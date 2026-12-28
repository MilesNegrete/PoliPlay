#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
bundle=build/linux/x64/release/bundle
test -x "$bundle/poliplay" || { echo "Run flutter build linux --release first." >&2; exit 1; }
version=$(awk '/^version:/ {print $2; exit}' pubspec.yaml)
desktop-file-validate linux/poliplay.desktop
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
mkdir -p "$stage/DEBIAN" "$stage/usr/lib" "$stage/usr/bin"
cp -a "$bundle" "$stage/usr/lib/poliplay"
ln -s ../lib/poliplay/poliplay "$stage/usr/bin/poliplay"
id=com.example.poliplay
install -Dm644 linux/poliplay.desktop "$stage/usr/share/applications/$id.desktop"
install -Dm644 Assets/poliplay.png "$stage/usr/share/icons/hicolor/512x512/apps/$id.png"
cat > "$stage/DEBIAN/control" <<CONTROL
Package: poliplay
Version: $version
Architecture: amd64
Section: multimedia
Priority: optional
Maintainer: Miles Negrete <milesnegrete@gmail.com>
Depends: libgtk-3-0t64, libmpv2, libepoxy0, libstdc++6, libwayland-egl1, desktop-file-utils
Description: Local library and player for books, photos, music and videos
CONTROL
dpkg-deb --root-owner-group -Zxz -z3 --build "$stage" "build/poliplay_${version}_amd64.deb"
