#!/bin/zsh
# Build the Stream Deck plugin folder and install it into Stream Deck.
#   scripts/build-plugin.sh            build + install + restart Stream Deck
#   scripts/build-plugin.sh --package  also produce build/<uuid>.streamDeckPlugin
set -euo pipefail
cd "${0:A:h}/.."

UUID="io.github.markcsegal.webcam-control.streamdeck"
OUT="build/${UUID}.sdPlugin"

swift build -c release --product WebcamControlStreamDeck
rm -rf "$OUT"
mkdir -p "$OUT/bin"
cp streamdeck/manifest.json "$OUT/"
cp .build/release/WebcamControlStreamDeck "$OUT/bin/webcam-control-streamdeck"
"$OUT/bin/webcam-control-streamdeck" --render-icons "$OUT/icons" >/dev/null
codesign --force --sign - "$OUT/bin/webcam-control-streamdeck"

if [[ "${1:-}" == "--package" ]]; then
  (cd build && rm -f "${UUID}.streamDeckPlugin" && zip -qr "${UUID}.streamDeckPlugin" "${UUID}.sdPlugin")
  echo "Packaged: build/${UUID}.streamDeckPlugin"
  exit 0
fi

PLUGINS="$HOME/Library/Application Support/com.elgato.StreamDeck/Plugins"
osascript -e 'quit app "Elgato Stream Deck"' 2>/dev/null || true
for i in {1..20}; do pgrep -x "Stream Deck" >/dev/null || break; perl -e 'select(undef,undef,undef,0.25)'; done
rm -rf "$PLUGINS/${UUID}.sdPlugin"
cp -R "$OUT" "$PLUGINS/"
open -a "Elgato Stream Deck"
echo "Installed: $PLUGINS/${UUID}.sdPlugin"
