# OBSBOT USB protocol notes

A findings log. Mark each claim as **verified** (observed on our hardware) or
**reported** (from someone else's work, unverified here).

## Background

OBSBOT cameras are UVC (USB Video Class) devices. Control comes in two layers:

1. **Standard UVC controls**: a Camera Terminal (exposure, focus, zoom, pan/tilt)
   and a Processing Unit (brightness, white balance, ...). Spec-defined.
2. **Vendor Extension Unit (XU)**: opaque byte blobs carrying the AI features
   (tracking, framing, gestures, HDR, background effects).

Requests use the standard UVC encoding: `bmRequestType` 0x21 (SET) / 0xA1 (GET),
`wValue = selector << 8`, `wIndex = unit << 8 | interface`.

## OBSBOT Meet 2 (USB 3564:fefb): verified 2026-12-04

Descriptor:

| Entity | ID | Notes |
|---|---|---|
| VideoControl interface | 0 | |
| Camera Terminal | 1 | bmControls `3a 3e 02`: AE mode, exposure abs/rel, focus abs, zoom abs/rel, pan-tilt abs/rel, roll abs, focus auto |
| Processing Unit | 3 | bmControls `df f7`: everything except gamma and hue-auto |
| Extension Unit | 2 | GUID `{9A1E7291-6843-4683-6D92-39BC7906EE49}`, 7 selectors (1–7), each GET_LEN = 60, GET_INFO = 0x03 (GET+SET) |

Ranges (GET_MIN/MAX/DEF): brightness 0–100 (def 50), contrast/saturation/sharpness/hue
0–100 (def 50), gain 1–64, backlight 0–18 (def 9), wb-temperature 2000–10000 K
(def 5000), exposure time 1–2500 (×100 µs, def 330), focus 0–100, zoom 0–100.

Verified writes: `wb-auto` 1↔0 and `wb-temperature` while auto is off take effect
and read back. Writes work from macOS without claiming the device.

XU selector snapshot (GET_CUR, idle, tracking state unknown at the time):

- sel 1, 3, 5: all zero
- sel 2: GET_CUR returned only 1 byte (`00`). This looks like a command/response
  channel, not a state register.
- sel 4: `01 00 ...`
- sel 6: `27 00 00 02 00 00 00 00 01 03 1e 00 00 01 01 00 00 00 00 00 01 00 21 00 00 01 03 00 00 00 00 1e 00 01 00 00 00 00 44 06 00 ...`, which looks like a live status block
- sel 7: `06 00 ...`

### Selector 6 status block: byte map (Meet 2)

Method: toggle one setting in OBSBOT Center, snapshot `webcamctl xu get 6`, diff.

| Byte | Meaning | Values | Confidence |
|---|---|---|---|
| 4 | current zoom (mirrors standard CT zoom) | 0–100; counts up/down while auto-framing zooms | verified |
| 6 | HDR | 0 off, 1 on | **verified** (on→off→round trip) |
| 13 | autofocus area | 1 face, 0 global | **verified** (face↔global round trip) |
| 14 | autofocus enabled (OBSBOT-side; standard `focus-auto` stayed 1 regardless). Writing standard `focus-auto 0` clears it (seen once by @naltatis, 2026-12-06) | 1 on, 0 off | likely |
| 15 | manual focus position (mirrors standard CT focus) | 0–100; `3c` after `set focus 60` (seen once by @naltatis, 2026-12-06) | likely |
| 24 | framing: single (1) vs group/off (0) | see table below | **verified** |
| 28 | framing sub-mode | see table below | **verified** |
| 32 | framing summary (single flag in high nibble, sub-mode in low) | see table below | **verified** |
| 17 | flickers during framing transitions | — | unknown |

AI framing modes (status bytes 24 / 28 / 32):

| Mode | 24 | 28 | 32 |
|---|---|---|---|
| off | 00 | 00 | 00 |
| group | 00 | ff | ff |
| single close-up | 01 | 00 | 10 |
| single upper body | 01 | 01 | 11 |

### Writes (Meet 2): verified 2026-12-04

The Meet 4K command format works on the Meet 2 at **XU unit 2, selector 6**
(SET_CUR, 60 bytes, `[param, nbytes, data...]` zero-padded). Every write below
was confirmed by reading selector 6 back. They also work while OBSBOT Center is running.

| Command | Bytes | Status effect |
|---|---|---|
| HDR on / off | `01 01 01` / `01 01 00` | byte 6 → 1 / 0 |
| Framing: group | `0d 02 00 ff` | 24/28/32 → 00/ff/ff |
| Framing: single close-up | `0d 02 01 00` | → 01/00/10 |
| Framing: single upper body | `0d 02 01 01` | → 01/01/11 |

| Tracking off | `00 01 00` | → 00/00/00 |
| Tracking on | `00 01 02` | resumes last framing mode (e.g. → 01/01/11) |

Not yet mapped: write command for focus area (byte 13, face/global).

Passive watching is noisy: live state (zoom animation) changes on its own, so
match one click to one snapshot.

### Focus (standard CT focus-auto / focus): verified 2026-12-31

Tested by the owner from the menu app on the Meet 2 and Meet SE: with `focus-auto 0`,
writing `focus` visibly changes the picture's focus, and `focus-auto 1` returns to
autofocus. Not yet tested on the Tiny 3.

### Pan/tilt (standard CT_PANTILT_ABSOLUTE, unit 1 sel 0x0D): verified 2026-12-04

Range ±648000 arc-sec (±180°), resolution 3600 (1°), default 0/0. Takes effect
with AI tracking off. Moves are animated, so an immediate GET_CUR returns the
in-flight position. **Pan reads back with inverted sign** (set +10° → reads
−10°); tilt matches. Zoom readback lags the same way.

## OBSBOT Meet SE (USB 3564:fefe): verified 2026-12-04

Same descriptor layout as the Meet 2: VC interface 0, CT unit 1, PU unit 3,
XU unit 2 with GUID `{9A1E7291-6843-4683-6D92-39BC7906EE49}`, selectors 1–7 (60 bytes).
Same standard controls, except **zoom range 0–12** (Meet 2: 0–100). Pan/tilt ±180°, 1° steps.

The selector 6 status block has the same structure. Bytes 4/6/13/14/24/28/32 mean the same.
Model-specific differences seen at idle: byte 10 (0x78 vs 0x1e), 15, 22 and 33. Meaning unknown.

Verified writes (selector 6, read back): HDR `01 01 01`/`01 01 00` → byte 6;
tracking `00 01 02` (resumed last mode, group) / `00 01 00` → 00/00/00;
group `0d 02 00 ff` → 00/ff/ff; close-up `0d 02 01 00` → 01/00/10;
upper body `0d 02 01 01` → 01/01/11. Identical to the Meet 2.

## OBSBOT Tiny 3 (USB 3564:ff02): standard controls verified 2026-12-10

Descriptor: VC interface 0, CT unit 1, PU unit 3, XU unit 2 with the same GUID
`{9A1E7291-6843-4683-6D92-39BC7906EE49}`, but **22 selectors** (Meets: 7). Selectors
1–15, 17–22 are 60 bytes; 2 returns 1 byte, 16 returns 2 bytes.

**Standard controls verified** (write + readback): brightness, wb-auto,
wb-temperature (2000–10000 K), zoom 0–100. Gain range 1–128 (Meets: 1–64).

**Pan/tilt** (CT_PANTILT_ABSOLUTE) drives the physical gimbal: range ±130°, 1° steps.
Pan reads back with the **same sign as written** (unlike the Meets). A move takes
~2–3 s to settle. AI tracking overrides it: with tracking on, writes are ignored.

**Firmware quirk, verified:** a write whose pan equals the **previous write's** pan
(a tilt-only move) sends pan somewhere wrong, e.g. (0,0)→(0,−20) lands at pan −29°,
and (15,0)→(15,10) lands at pan 0°. Changing pan by even 1 arc-second avoids it in
every case tried. `setPanTilt` therefore adds a few arc-seconds of offset that never
repeats the last write (harmless on the Meet 2: accepted, no movement).

### Tiny 3 AI controls: verified 2026-12-10 (firmware updated that day via OBSBOT Center 2.0.18)

The Tiny 2 command set published by **OpenFoxes/Tiny4Linux** (EUPL-1.2, read as
reference only) works on the Tiny 3. It uses the same channel and framing as the Meets
(unit 2, **selector 6**, 60-byte `[param, nbytes, data...]`) but a different param: AI mode
is **`16 02 <mode> <sub>`**. Each write was sent once and confirmed by reading selector 6
(with OBSBOT Center running; Center showed the changes).

| Command | Bytes | Status byte 24 / 28 |
|---|---|---|
| Tracking off | `16 02 00 00` | 00 / 00 |
| Human (normal) | `16 02 02 00` | 02 / 00 |
| Human, upper body | `16 02 02 01` | 02 / 01 |
| Human, close-up | `16 02 02 02` | 02 / 02 |
| Group | `16 02 01 00` | 01 / 00 |
| Desk (gimbal tilts to −29° to show the desk; light purple) | `16 02 05 00` | 05 / 00 |
| HDR on / off | `01 01 01` / `01 01 00` | byte 6 → 1 / 0 (same as the Meets) |

- Byte 24 shows **`06` for ~1–3 s** during a mode change (Person start reached `02`
  after 2.7 s, with selectors 3 and 9 → `01`). Treat it as "mode change pending".
- **Upper body / close-up do nothing visible on the Tiny 3**: the commands read back
  (byte 28 → 01/02) but the shot doesn't change and Center doesn't offer them.
  The app offers Person and Group only.
- **HDR while tracking wedges the camera.** After an HDR change in Person mode, the
  next AI command (off, person, group) within ~10 s, and still at 10 s, left byte 24
  stuck at `06`. That happened in 3 of 3 runs, and at 80 s it was fine. While stuck,
  the camera ignores every AI command, OBSBOT Center's included, and the light stays
  blue with no tracking. Sleeping and waking the camera clears it (it then applies the
  last command it got). With tracking off, HDR on/off followed **3 s later** by
  Person→Group→off was clean twice. But in the app, HDR on (in Manual) and then
  switching to AI a moment later wedged it too (the light stayed green that time).
  So the window applies whether tracking is on or off, and its length is unknown.
  **Decision: no HDR control for the Tiny 3** (`AIProtocol.supportsHDR`). Set it in
  OBSBOT Center if needed, and retest after firmware updates. Off within 5 s of Person
  starting, with no HDR change, is clean.
- Selector 9: `01` Person, `ff` Group, `00` off. Sleep: byte 2 `01` (tilt goes to
  −84°, lens down), plus bytes 9 (`01→03`) and 43 (`00→01`).
- Turning AI on in OBSBOT Center also flips selectors 3 and 9 `00 → 01`.
- **Zoom is independent of AI tracking** on the Tiny 3 (the gimbal follows the person;
  zoom stays user-controlled). On the Meets, AI framing drives the zoom.
- Desk: in, out, desk→Person and Person→off all clean; leaving desk re-levels the gimbal.
- Light colors: green = on (AI off), blue = Person tracking, purple = Group or Desk.
- Reported for the Tiny 2, **not tried here**: `16 02 02 03` headless, `16 02 02 04`
  lower body, `16 02 03 00` hand, `16 02 04 00` whiteboard (no whiteboard to test);
  status byte 2 = sleep, byte 33 = tracking speed. The Tiny 2's selector 2 "framed"
  commands (sleep, presets, speed) carry sequence numbers and checksums: not used.

Idle snapshot before the firmware update (AI tracking on):

```
00: 2e 00 00 00 00 00 00 01 00 01 78 00 00 01 01 00
16: 00 00 00 00 01 00 21 00 02 00 43 00 00 00 00 1e
32: 00 03 10 00 00 00 00 00 08 00 00 00 03 01 01 00
```

Turning AI tracking off (on the camera) changed only **byte 24: 02 → 00**. That's a
likely tracking flag, but a single observation. Other selectors at idle: 3, 4, 9 `01`;
7 `06`; 10 `01 01`; 14 `3e a0 06`; the rest zero.

## Prior art (reported, unverified)

- **samliddicott/meet4k** (LGPL-2.1, Rust/Linux), for the **Meet 4K**. Uses XU
  **unit 6, selector 6**, 60-byte zero-padded writes of `[param, nbytes, data...]`:
  - effect: `00 01 {00 off | 01 background | 02 track}`
  - HDR `01 01 {0|1}`, face auto-exposure `03 01 {0|1}`
  - field of view `04 01 {00=86° | 01=78° | 02=65°}`
  - background mode `05 01 {01 solid | 11 bitmap | 12 blur}`, blur level `06 01 <0..64>`
  - noise reduction `0a 01 {0|1}`, sleep timeout `0b 02 <u16 LE seconds>`
  - auto-frame `0d 02 {00 ff group | 01 00 face | 01 01 body}`
  - status read: GET_CUR unit 6 sel 6 (60 bytes)
  - Note: the Meet 2 XU is unit **2**, not 6, so these won't transfer verbatim.
    They might still match a Meet 4K.
- **Tiny 2 write-up** (dev.to, "I reverse engineered a webcam so Claude could
  point it at things"): framed "V3" command packets on XU selector 2, flat status
  reads on selector 6. This matches the shape of what the Meet 2 exposes.
- **lxman/obsbot-mcp**: Tiny 2 controller with a raw XU get/set debug probe.

## Method for the vendor features

1. Read-only diffing: run `webcamctl xu watch 6` while toggling each feature in
   OBSBOT Center, and record which bytes change. That tells us how to read state.
2. Port the Tiny 2 packet framing to selector 2, send only known-shaped commands,
   and confirm the effect through selector 6. **No fuzzing**: random XU writes risk
   factory resets or worse.
3. Fallback: capture OBSBOT Center's USB traffic on Windows (USBPcap) or Linux
   (usbmon). On macOS that requires disabling SIP.
