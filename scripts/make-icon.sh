#!/bin/sh
# Builds Resources/AppIcon.icns from scripts/make-icon.swift: one 1024 drawing, scaled to every size macOS wants.
# Work files stay in .build/icon of this repo
set -eu
cd "$(dirname "$0")/.."
WORK="$(pwd)/.build/icon"
SET="$WORK/AppIcon.iconset"
rm -rf "$WORK"
mkdir -p "$SET"
swift scripts/make-icon.swift "$WORK/icon-1024.png"
for SIZE in 16 32 128 256 512; do
  DOUBLE=$((SIZE * 2))
  sips -z "$SIZE" "$SIZE" "$WORK/icon-1024.png" --out "$SET/icon_${SIZE}x${SIZE}.png" > /dev/null
  sips -z "$DOUBLE" "$DOUBLE" "$WORK/icon-1024.png" --out "$SET/icon_${SIZE}x${SIZE}@2x.png" > /dev/null
done
iconutil -c icns "$SET" -o Resources/AppIcon.icns
rm -rf "$WORK"
echo "wrote Resources/AppIcon.icns"
