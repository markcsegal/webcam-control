# CLAUDE.md: Webcam Control

Context for anyone (human or Claude) working in this repo: what it is, why it
exists, how it works, the decisions behind it, and where it's going.

## Why this exists

OBSBOT webcams normally need **OBSBOT Center** (vendor app, account sign-in,
background service, network traffic) and OBSBOT's Stream Deck plugin. The owner
didn't trust that software and wanted to control the cameras with code we wrote
ourselves: **no vendor software, no third-party libraries, no network**. We read
other people's reverse-engineering work as reference, but depend on none of it.

What the owner cares about, in priority order:
1. AI framing: tracking on/off and framing mode (close-up / upper body / group)
2. Manual framing: tracking off, then zoom and re-aim, so the shot stops bouncing around
3. White balance / lighting
4. Usable from both a **menu bar app** (when no Stream Deck is attached) and a
   **Stream Deck Mini** (6 keys, one of which is "Back")

## What's here

| Path | What |
|---|---|
| `Sources/CUVC` | C shim over IOKit: enumerate USB devices, read config descriptors, control transfers on endpoint 0 |
| `Sources/ObsbotKit` | Swift core: descriptor parsing (`UVCLayout`), standard UVC controls, vendor XU access, AI controls, pan/tilt, `ManualControl`, `SharedSettings` |
| `Sources/webcamctl` | CLI |
| `Sources/WebcamControl` | Menu bar app (SwiftUI `MenuBarExtra`) |
| `Sources/WebcamControlStreamDeck` | Stream Deck plugin: **native Swift binary** speaking the Stream Deck WebSocket protocol directly (no Elgato SDK, no Node). Icons are drawn in code (`Icons.swift`) |
| `streamdeck/manifest.json` | Plugin manifest |
| `scripts/build-app.sh` | Build `.app`, install to `~/Applications` (`--open` to launch) |
| `scripts/build-plugin.sh` | Build plugin, install into Stream Deck (restarts the Stream Deck app); `--package` for a `.streamDeckPlugin` |
| `scripts/release.sh` | Build + Developer ID sign + notarize + staple; outputs to `build/release/` (app as a `.dmg`) |
| `scripts/make-dmg.sh` | Drag-to-Applications disk image (Finder layout via AppleScript; Finder may ask for automation permission once) |
| `scripts/make-icon.swift`, `scripts/make-dmg-background.swift` | Draw the app icon and DMG background in code; outputs committed in `assets/` |
| `scripts/make-store-assets.swift` | Elgato Marketplace app icon (288×288), thumbnail and gallery images (1920×960) into `store/`, from `assets/AppIcon.png` and the deck screenshots (cropped to the keys) |
| `docs/PROTOCOL.md` | **Hardware findings log.** Read this before touching any vendor command |

IDs: app `io.github.markcsegal.webcam-control`, plugin
`io.github.markcsegal.webcam-control.streamdeck`. The owner has no domain, so the
IDs use the GitHub namespace. Settings live in the app's defaults domain and are
shared via `SharedSettings` (selected camera, pan direction).

## How the cameras are controlled

- Cameras are **UVC** devices. Requests: `bmRequestType` 0x21/0xA1,
  `wValue = selector << 8`, `wIndex = unit << 8 | interface`. Sent with IOKit
  `DeviceRequestTO` **without claiming the device**, so video keeps streaming in
  Zoom etc. while we adjust.
- Unit IDs are **parsed from each camera's descriptor**, never hard-coded.
- **Standard UVC controls** cover white balance, brightness, exposure, zoom and pan/tilt.
- **Vendor extension unit** (unit 2, GUID `{9A1E7291-6843-4683-6D92-39BC7906EE49}`),
  **selector 6**: 60-byte writes `[param, nbytes, data...]`, and GET_CUR returns a
  60-byte status block. Tracking `00 01 {00|02}`, HDR `01 01 {0|1}`, framing
  `0d 02 ..`. Status bytes: 4 zoom, 6 HDR, 13 focus area, 24/28/32 framing.
  Full details and verification history are in `docs/PROTOCOL.md`.

### Verified models (AI controls enabled)
- **Meet 2**, 3564:fefb
- **Meet SE**, 3564:fefe (same protocol; zoom range 0–12 instead of 0–100)
- **Tiny 3**, 3564:ff02: `AIProtocol.tiny`, Tiny 2 command set `16 02 <mode> <sub>`
  on selector 6. Person, Group and Desk. Zoom stays user-controlled during tracking.
  **No HDR control**: an AI command soon after an HDR change wedges the camera until
  it sleeps. Retest when the firmware changes.

Any other OBSBOT camera gets **standard controls only** (`Obsbot.aiVerifiedProducts`).

Tiny 3 gimbal: pan/tilt ±130°, pan reads back with the sign as written, and the
firmware mishandles a repeated pan value, so `setPanTilt` never repeats one.

## Rules

- **Never fuzz vendor writes.** Send only known command shapes and confirm every
  effect by reading selector 6 back. Random XU writes risk factory resets or worse.
- **Gate AI features by verified product ID.** Add a model only after testing it
  on hardware and recording the results in `docs/PROTOCOL.md`.
- **Method for mapping a feature:** one click in OBSBOT Center, then
  `webcamctl xu get 6`, then diff the result. Passive `xu watch` is noisy, because
  zoom animation and other live state change on their own.
- **No dependencies** (Apple frameworks only) and **no network code**.
- Don't use "OBSBOT" in the product name or logo; "for OBSBOT cameras" in
  descriptions is fine. Keep the not-affiliated notice.
- Never print signing secrets. The notary password lives in the keychain profile
  `webcam-control-notary`.

## Known quirks (and how the code handles them)

- **Pan reads back with inverted sign** on the Meets (`panReadbackInverted`), and **readback lags** (moves are animated).
  `ManualControl` keeps its own target and resyncs from the camera after 1 s idle.
- **Video apps mirror the self-view**, so left/right follow the mirrored preview by
  default (`SharedSettings.panFollowsMirroredPreview`, toggled by the **Reverse left/right** switch on the menu app's Manual view; on = un-mirrored).
- **Kelvin semantics:** low K makes the picture look cooler, high K warmer. The UI
  says "cooler ↔ warmer" rather than naming light sources (the owner found
  "Lamp/Shade" presets confusing).
- **Menu bar panel drift:** AppKit windows resize from the bottom, so `TopAnchor`
  re-pins the top edge under the menu bar.
- **Stream Deck titles can't be sized**, so labels are drawn into the key images.
- The **camera has no auto brightness**; "Auto brightness" in the UI means the camera's default value.

## UX decisions (from the owner)

- Menu app: one **AI tracking | Manual** switch, showing only that mode's
  controls in a fixed-height area so the panel doesn't jump. HDR, Auto white
  balance and Auto brightness are uniform switch rows, and each slider appears
  only when its Auto switch is off. **Every on/off setting is a switch row**
  (`SwitchRow`: label left, switch right), never a checkbox: that includes
  Reverse left/right (in the Manual view) and Open at login.
- Stream Deck (Mini): main page = Back · **AI Framing** (cycles close-up → upper
  body → group; resumes AI from manual) · **Manual** (a Stream Deck folder). The
  manual folder holds the arrows and Zoom (tap in, hold out). Held keys
  accelerate. HDR, WB and brightness keys are optional extras.
- Updates: the version number at the bottom left of the panel opens the GitHub Releases
  page (tooltip "Check for updates"). No network check and no age reminder: updates will be rare.
- Never drive all cameras at once. The Stream Deck follows the camera selected in the menu app.

## Build & release

```sh
swift build -c release                 # everything
scripts/build-app.sh --open            # dev install of the app
scripts/build-plugin.sh                # dev install of the plugin
git tag -a vX.Y.Z -m "..." && scripts/release.sh   # signed + notarized artifacts
```
`release.sh` uses the "Developer ID Application: Mark Segal (DK8VR87PYL)"
certificate (login keychain) and the notary keychain profile `webcam-control-notary`.
Tag first. The release version comes from the latest tag, and moving a pushed tag
needs a force-push, so prefer a new patch version.

Commit messages end with the Claude co-author line when Claude made the change.

## Status (2026-12-05)

Done:
- Meet 2 and Meet SE fully working: CLI, menu bar app (open at login works),
  Stream Deck plugin (tested by the owner on a Mini)
- Multi-camera support: AI gated per model, duplicate names get serial suffixes,
  selection remembered by serial
- MIT license, public README, real IDs
- Developer ID signing and notarization pipeline (artifacts in `build/release/`, not committed)
- App icon and drag-to-Applications DMG installer (v0.1.2)

Decided:
- Keep the git history as is (the owner is fine with their email being public).
- Distribute via GitHub Releases first, then the Elgato Marketplace. The Mac App
  Store only if there's demand (it would need sandboxing plus the
  `com.apple.security.device.usb` entitlement, and app review).

- **Public since 2026-12-04**: https://github.com/markcsegal/webcam-control, with
  latest release **v0.1.6** (2026-12-10: Marketplace-style plugin description naming the
  Tiny 3; DMG, plugin, CLI, SHA256SUMS). v0.1.5 added Tiny 3 AI tracking (Person / Group
  / Desk, no HDR on the Tiny 3). Marketplace listing text follows Light Control's style
  (what it controls, "talks to the camera directly, no extra app required", "Unofficial;
  not affiliated"). v0.1.4 added Tiny 3 standard
  controls + the pan/tilt fix and the Reverse left/right switch. v0.1.3 made the plugin
  Marketplace-ready (SDK 3/DRM, Stream Deck 7.1+, white list icons). Repo topics and a
  search-friendly description are set; the README has real screenshots.

Next:
1. Announce: Reddit (r/streamdeck, r/macapps, OBSBOT communities), Show HN, planned
   for after the Marketplace listing. Drafts were written in the session that went public.
2. Elgato Marketplace: **v0.1.6 plugin submitted for review 2026-12-10** (assets from
   `store/`). The Maker Console has no AI toggle: AI use is declared by an "AI disclosure:"
   paragraph appended to the listing description (Claude wrote much of the code, owner
   directed and hardware-tested, images drawn by code). Review takes 4–10 working days;
   feedback arrives by email from maker@elgato.com. Next: respond to review feedback; once listed, link it
   from the README. SDKVersion 3 enables DRM, so never write into the plugin folder at runtime.
3. No Homebrew cask (owner decided 2026-12-31).
4. Tiny 2: same command set (Tiny4Linux) plus upper body / close-up. Open question
   for the owner: allow "community-reported" models (would relax the verified-only rule).
5. Ideas: saved-shot key (recall zoom + aim); face/global focus **write**
   (byte 13 can be read but the command isn't mapped yet); more models via
   community `webcamctl info` / `xu get 6` reports.
