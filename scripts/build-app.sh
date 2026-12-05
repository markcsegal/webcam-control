#!/bin/zsh
# Build the menu bar app as a proper .app bundle (no Dock icon) and install it
# to ~/Applications. Ad-hoc signed; nothing leaves this machine.
set -euo pipefail
cd "${0:A:h}/.."

APP_NAME="Webcam Control"
BUNDLE_ID="io.github.markcsegal.webcam-control"
OUT="build/${APP_NAME}.app"

swift build -c release --product WebcamControl
swift build -c release --product webcamctl

rm -rf "$OUT"
mkdir -p "$OUT/Contents/MacOS" "$OUT/Contents/Resources"
cp .build/release/WebcamControl "$OUT/Contents/MacOS/WebcamControl"
# Bundle the CLI too so the Stream Deck plugin can find a stable path later.
cp .build/release/webcamctl "$OUT/Contents/Resources/webcamctl"
# App icon, drawn in code by scripts/make-icon.swift (regenerate with: swift scripts/make-icon.swift).
cp assets/AppIcon.icns "$OUT/Contents/Resources/AppIcon.icns"

VERSION=$(git describe --tags --always 2>/dev/null || echo dev)
SHORT_VERSION=$(git describe --tags --abbrev=0 2>/dev/null | sed 's/^v//' || true)
SHORT_VERSION=${SHORT_VERSION:-0.0.0}
cat > "$OUT/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>${APP_NAME}</string>
  <key>CFBundleDisplayName</key><string>${APP_NAME}</string>
  <key>CFBundleIdentifier</key><string>${BUNDLE_ID}</string>
  <key>CFBundleExecutable</key><string>WebcamControl</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>${SHORT_VERSION}</string>
  <key>CFBundleVersion</key><string>${VERSION}</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST

codesign --force --deep --sign - "$OUT"

# Release builds (scripts/release.sh) stop here and sign/notarize themselves.
[[ "${SKIP_INSTALL:-}" == "1" ]] && { echo "Built: $OUT"; exit 0; }

DEST="$HOME/Applications/${APP_NAME}.app"
mkdir -p "$HOME/Applications"
pkill -x ObsbotMenu 2>/dev/null || true
pkill -x WebcamControl 2>/dev/null || true
rm -rf "$DEST"
cp -R "$OUT" "$DEST"
echo "Installed: $DEST"
[[ "${1:-}" == "--open" ]] && open "$DEST"
