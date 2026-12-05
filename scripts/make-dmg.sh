#!/bin/zsh
# Package an app into a drag-to-Applications disk image.
# Usage: scripts/make-dmg.sh <path/to/App.app> <output.dmg>
# Signing and notarizing the .dmg is left to the caller (scripts/release.sh).
set -euo pipefail
cd "${0:A:h}/.."

APP="$1"; DMG="$2"
NAME=$(basename "$APP" .app)
STAGE="build/dmg-stage"; RW="build/dmg-rw.dmg"; VOL="/Volumes/$NAME"

[[ -d "$VOL" ]] && hdiutil detach "$VOL" -quiet || true
rm -rf "$STAGE" "$RW" "$DMG"; mkdir -p "$STAGE/.background"
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
cp assets/dmg-background.tiff "$STAGE/.background/background.tiff"

hdiutil create -quiet -volname "$NAME" -srcfolder "$STAGE" -fs HFS+ -format UDRW -ov "$RW"
DEV=$(hdiutil attach -readwrite -noverify -noautoopen "$RW" | awk '/\/Volumes\//{print $1; exit}')

# Lay out the Finder window: background, big icons, app on the left, Applications on the right.
# (Finder may ask once for permission to be controlled; without it the image still works, unstyled.)
osascript <<OSA || echo "warning: couldn't style the disk image window (Finder automation denied?)" >&2
tell application "Finder"
  tell disk "$NAME"
    open
    set current view of container window to icon view
    set toolbar visible of container window to false
    set statusbar visible of container window to false
    set the bounds of container window to {200, 120, 860, 520}
    set opts to the icon view options of container window
    set arrangement of opts to not arranged
    set icon size of opts to 128
    set text size of opts to 13
    set background picture of opts to file ".background:background.tiff"
    set position of item "$NAME.app" of container window to {170, 190}
    set position of item "Applications" of container window to {490, 190}
    update without registering applications
    delay 1
    close
  end tell
end tell
OSA

chmod -Rf go-w "$VOL" 2>/dev/null || true
sync
hdiutil detach "$DEV" -quiet
hdiutil convert "$RW" -quiet -format UDZO -imagekey zlib-level=9 -o "$DMG"
rm -rf "$RW" "$STAGE"
echo "Built: $DMG"
