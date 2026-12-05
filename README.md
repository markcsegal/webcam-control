# Webcam Control

Local, dependency-free control of OBSBOT webcams on macOS (menu bar app + CLI), built to replace
OBSBOT Center and the vendor Stream Deck plugin.

- No vendor SDK, no third-party libraries, no network access: only Apple's IOKit.
- Works while the camera is in use (Zoom, Meet, etc.). It sends UVC control
  requests on USB endpoint 0 and never claims the device from the system driver.
- Unit IDs are parsed from each camera's USB descriptors rather than hard-coded,
  so mixed models (Meet 2, Meet 4K, ...) can be supported side by side.

## Layout

```
Sources/CUVC        C shim over IOKit: enumerate, read descriptors, control transfers
Sources/ObsbotKit   Swift core: descriptor parsing, standard UVC controls, vendor XU access
Sources/webcamctl   CLI
Sources/WebcamControlStreamDeck  Stream Deck plugin (native; raw WebSocket protocol, icons drawn in code)
streamdeck/manifest.json        plugin manifest
Sources/WebcamControl  Menu bar app (SwiftUI); scripts/build-app.sh bundles + installs to ~/Applications
docs/PROTOCOL.md    What we know about the hardware (findings log)
```

Planned front-ends on top of `ObsbotKit`: a menu bar app and an Elgato Stream Deck plugin.

## Build & use

```sh
swift build -c release
.build/release/webcamctl list
.build/release/webcamctl get
.build/release/webcamctl set wb-auto 0
.build/release/webcamctl set wb-temperature 5000
.build/release/webcamctl status
.build/release/webcamctl track toggle
.build/release/webcamctl frame closeup     # off | group | closeup | upper
.build/release/webcamctl hdr on
.build/release/webcamctl xu watch 6     # reverse-engineering aid: shows vendor state byte changes
```

## Status

| Feature | Status |
|---|---|
| White balance (auto / Kelvin), brightness, contrast, saturation, sharpness, gain, backlight, anti-flicker, exposure, focus, zoom | Working (standard UVC) |
| AI tracking on/off, framing (group / close-up / upper body), HDR | Working on Meet 2 (vendor XU, see docs/PROTOCOL.md) |
| Face vs global focus | Readable; write not yet mapped |
| Menu bar app (`scripts/build-app.sh --open`) | Working: tracking, framing, manual hold/zoom/aim, HDR, white balance, brightness |
| Manual pan/tilt | Working (standard UVC; only applies with tracking off) |
| Stream Deck plugin (`scripts/build-plugin.sh`) | Working: AI framing cycle, manual, aim, zoom, center |
