#!/bin/sh
set -eu
root=$(cd "$(dirname "$0")/.." && pwd)
bundle="$root/build/linux/x64/release/bundle"
data=${XDG_DATA_HOME:-"$HOME/.local/share"}
id=com.example.poliplay
test -x "$bundle/poliplay" || { echo "Run flutter build linux first." >&2; exit 1; }
install -Dm644 "$bundle/data/flutter_assets/Assets/poliplay.png" "$data/icons/hicolor/512x512/apps/$id.png"
mkdir -p "$data/applications"
awk -v bin="$bundle/poliplay" '
  /^Exec=/ { print "Exec=\"" bin "\" %f"; next }
  { print }
' "$root/linux/poliplay.desktop" > "$data/applications/$id.desktop"
update-desktop-database "$data/applications"
