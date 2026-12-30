#!/usr/bin/env bash
# Build minimalttab/AppIconLegacy.icns from minimalttab/AppIcon.icon.
# macOS 14 and 15 read this file (CFBundleIconFile). macOS 26 and later read the
# compiled .icon (CFBundleIconName). Xcode's own AppIcon.icns stops at 256 px.
# Needs Xcode (ictool, iconutil) and ImageMagick (magick).
set -euo pipefail
# shellcheck source=scripts/lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

ictool="$(xcode-select -p)/../Applications/Icon Composer.app/Contents/Executables/ictool"
iconset="$(mktemp -d)/AppIconLegacy.iconset"
mkdir -p "$iconset"
render() {
  "$ictool" "$ROOT/minimalttab/AppIcon.icon" --export-image --output-file "$iconset/$2" \
    --platform macOS --rendition Default --width "$1" --height "$1" --scale 1 >/dev/null
  magick "$iconset/$2" -depth 8 -strip "PNG32:$iconset/$2"
}
for size in 16 32 128 256 512; do
  render "$size" "icon_${size}x${size}.png"
  render "$((size * 2))" "icon_${size}x${size}@2x.png"
done
iconutil -c icns "$iconset" -o "$ROOT/minimalttab/AppIconLegacy.icns"
echo "wrote minimalttab/AppIconLegacy.icns"
