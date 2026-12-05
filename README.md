# obsbot-control

Local, dependency-free control of OBSBOT webcams on macOS, built to replace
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
Sources/obsbotctl   CLI
Sources/ObsbotMenu  Menu bar app (SwiftUI); scripts/build-app.sh bundles + installs to ~/Applications
docs/PROTOCOL.md    What we know about the hardware (findings log)
```

Planned front-ends on top of `ObsbotKit`: a menu bar app and an Elgato Stream Deck plugin.

## Build & use

```sh
swift build -c release
.build/release/obsbotctl list
.build/release/obsbotctl get
.build/release/obsbotctl set wb-auto 0
.build/release/obsbotctl set wb-temperature 5000
.build/release/obsbotctl status
.build/release/obsbotctl track toggle
.build/release/obsbotctl frame closeup     # off | group | closeup | upper
.build/release/obsbotctl hdr on
.build/release/obsbotctl xu watch 6     # reverse-engineering aid: shows vendor state byte changes
```

## Status

| Feature | Status |
|---|---|
| White balance (auto / Kelvin), brightness, contrast, saturation, sharpness, gain, backlight, anti-flicker, exposure, focus, zoom | Working (standard UVC) |
| AI tracking on/off, framing (group / close-up / upper body), HDR | Working on Meet 2 (vendor XU, see docs/PROTOCOL.md) |
| Face vs global focus | Readable; write not yet mapped |
| Menu bar app (`scripts/build-app.sh --open`) | Working: tracking, framing, manual hold/zoom/aim, HDR, white balance, brightness |
| Manual pan/tilt | Working (standard UVC; only applies with tracking off) |
| Stream Deck plugin | Planned |
