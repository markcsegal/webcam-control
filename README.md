<img src="assets/AppIcon.png" width="96" alt="Webcam Control icon">

# Webcam Control

**An open-source OBSBOT Center alternative for Mac.** Control your OBSBOT Tiny 3,
Meet 2 or Meet SE webcam from the menu bar or a Stream Deck **without OBSBOT's software**:
no account, no vendor app running in the background, nothing sent over the network.

<img src="docs/images/menu.png" width="300" alt="Webcam Control menu bar panel: camera picker, AI tracking or Manual, framing modes, HDR, auto white balance, auto brightness">

- **Menu bar app**: AI tracking or manual mode, framing (Meet: close-up / upper
  body / group; Tiny 3: person / group / desk), manual aim and zoom, HDR, white balance, brightness, focus. It lives only in the
  menu bar: no Dock icon, no main window to keep open. Opens at login if you want.
- **Stream Deck plugin**: AI framing cycle, manual aim (hold to accelerate), zoom,
  HDR, white balance and brightness keys, each showing live camera state.
- **`webcamctl`**: a command-line tool for scripting and automation.

> **Not affiliated with, endorsed by, or supported by OBSBOT or Remo Tech.**
> "OBSBOT" is their trademark, used here only to say which cameras this works with.

## Download

Get the latest version from the **[Releases page](https://github.com/markcsegal/webcam-control/releases/latest)**.
Everything is signed and notarized by Apple, so it opens without security warnings.

- **Menu bar app**: download `Webcam-Control-x.y.z.dmg`, open it, and drag
  **Webcam Control** into **Applications**. Then open it from Applications; it
  appears as a camera icon in the menu bar.
- **Stream Deck plugin**: download the `.streamDeckPlugin` file and double-click it.
  The Stream Deck app (7.1 or later) installs it.
- **Command-line tool** (optional): `webcamctl-x.y.z-macos.zip`.

Requires macOS 14 or later.

**Updates:** the app never goes online, so it can't tell you about new versions. Click
the version number at the bottom left of the menu bar panel to open the latest release.
To get an email when a new version comes out, use **Watch → Custom → Releases** at the
top of this page on GitHub (needs a free GitHub account).

## Supported cameras

| Camera | USB ID | Standard controls | AI controls (tracking, framing, HDR) |
|---|---|---|---|
| OBSBOT Meet 2 | 3564:fefb | ✓ | ✓ verified |
| OBSBOT Meet SE | 3564:fefe | ✓ | ✓ verified |
| OBSBOT Tiny 3 | 3564:ff02 | ✓ verified (gimbal pan/tilt, zoom, white balance, brightness) | ✓ verified (person / group / desk; no HDR, see notes) |
| Other OBSBOT models | 3564:* | ✓ (zoom, aim, white balance, brightness, ...) | not enabled until verified |

AI commands are only sent to models verified on real hardware. Other OBSBOT cameras
get the standard webcam controls every UVC camera supports. To help add a model,
run `webcamctl info` and `webcamctl xu get 6` and open an issue with the output.

## Why

OBSBOT Center wants an account, runs in the background and talks to the internet,
just to switch your webcam's framing mode. It also can't sit quietly in the menu
bar: its main app has to stay open in the Dock. This project replaces it, and OBSBOT's
Stream Deck plugin, with small native tools that talk to the camera over USB and
nothing else.

## How it works

Everything is local USB control requests through Apple's IOKit, with no third-party
libraries and no network code. The camera stays usable by Zoom, Meet and other apps
while you adjust it.

- **Standard controls** (white balance, brightness, zoom, pan/tilt, ...) use the
  UVC (USB Video Class) spec.
- **AI features** use OBSBOT's vendor extension unit. The command format was
  documented by observing the camera's own status reports. See
  [docs/PROTOCOL.md](docs/PROTOCOL.md).

## Install from source

Requires macOS 14+ and Xcode command-line tools (`xcode-select --install`).

```sh
git clone https://github.com/markcsegal/webcam-control.git
cd webcam-control
scripts/build-app.sh --open      # menu bar app → ~/Applications/Webcam Control.app
scripts/build-plugin.sh          # Stream Deck plugin (restarts the Stream Deck app)
swift build -c release           # CLI at .build/release/webcamctl
```

### Stream Deck

A real setup on a 6-key Stream Deck Mini, with a main page and two folders:

| Main page | Manual folder | Image folder |
|---|---|---|
| <img src="docs/images/deck-main.png" width="260" alt="Main page: Back, AI Framing showing Upper body, Manual folder, HDR On"> | <img src="docs/images/deck-manual.png" width="260" alt="Manual folder: Back, aim up/down/left/right, zoom tap-in hold-out"> | <img src="docs/images/deck-image.png" width="260" alt="Image folder: brightness up/down, auto white balance, warmer, cooler"> |

- **AI Framing**: each press cycles the camera's framing modes (Meet: close-up →
  upper body → group; Tiny 3: person → group → desk), and the key shows the current mode. From manual, it resumes AI.
- **Manual**: a Stream Deck folder holding the aim arrows and **Zoom (tap in,
  hold out)**. The first press switches the camera to manual and holds the shot.
  Held keys accelerate.
- Keys show live state: HDR on/off, white balance Auto or Kelvin, brightness value.

<details><summary>All actions</summary>

<img src="docs/images/deck-actions.png" width="280" alt="Webcam Control actions in the Stream Deck app">

</details>

## CLI

```sh
webcamctl status                       # tracking, framing, HDR, focus, zoom
webcamctl track on|off|toggle          # tracking on resumes the last framing mode
webcamctl frame closeup|upper|group|off  # Tiny 3: person|group|desk|off
webcamctl hdr on|off|toggle
webcamctl set wb-auto 0 && webcamctl set wb-temperature 4500
webcamctl pantilt 5 -2                 # manual aim in degrees (tracking off)
webcamctl -c "meet se" status          # pick a camera when several are connected
```

## Notes

- **Tiny 3 HDR** isn't offered: with the current firmware, changing HDR and then AI
  tracking soon after can freeze the camera's tracking until it sleeps. Set HDR in
  OBSBOT Center if you need it.
- **Left/right** follow a mirrored self-view (what video apps show by default).
  If they feel backwards (it depends on your video app and its mirror setting), turn on **Reverse left/right** in the menu app's Manual view.
- **White balance** in Kelvin describes the room's light: lower values make the
  picture cooler, higher values make it warmer.

## Credits

- [samliddicott/meet4k](https://github.com/samliddicott/meet4k) (LGPL-2.1) documented
  the Meet 4K command format that turned out to work on the Meet 2 and Meet SE.
  No code was copied; this project reimplements the protocol from scratch.
- [OpenFoxes/Tiny4Linux](https://github.com/OpenFoxes/Tiny4Linux) (EUPL-1.2) documented
  the Tiny 2 AI command set that turned out to work on the Tiny 3. Again, no code was copied.
- Thanks also to [lxman/obsbot-mcp](https://github.com/lxman/obsbot-mcp) for
  publishing OBSBOT reverse-engineering work.

### Contributors

- [Michael Geers (@naltatis)](https://github.com/naltatis) contributed the auto focus
  switch and manual focus slider ([#1](https://github.com/markcsegal/webcam-control/pull/1)). Thank you!

## License

[MIT](LICENSE). Provided as is, with no warranty. Sending commands to hardware is at
your own risk; this project only sends commands verified on the listed models.
