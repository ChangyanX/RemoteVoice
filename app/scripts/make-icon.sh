#!/bin/zsh
# Render the icon (make-icon.swift) and build Resources/AppIcon.icns.
set -euo pipefail
ROOT=${0:A:h:h}
TMP=$(mktemp -d)
swiftc "$ROOT/scripts/make-icon.swift" -o "$TMP/make-icon"
"$TMP/make-icon" "$TMP/icon-1024.png"
SET="$TMP/AppIcon.iconset"; mkdir -p "$SET"
for s in 16 32 128 256 512; do
  sips -z $s $s "$TMP/icon-1024.png" --out "$SET/icon_${s}x${s}.png" >/dev/null
  sips -z $((s*2)) $((s*2)) "$TMP/icon-1024.png" --out "$SET/icon_${s}x${s}@2x.png" >/dev/null
done
mkdir -p "$ROOT/Resources"
iconutil -c icns "$SET" -o "$ROOT/Resources/AppIcon.icns"
rm -rf "$TMP"
echo "wrote $ROOT/Resources/AppIcon.icns"
