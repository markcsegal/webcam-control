import Foundation
import ObsbotKit

let usage = """
webcamctl — Webcam Control CLI for OBSBOT webcams (no vendor software, no network)

USAGE
  webcamctl status                       AI tracking, framing, HDR, focus, zoom
  webcamctl track on|off|toggle          AI tracking (on resumes last framing mode)
  webcamctl frame <mode>                 Meet: off|closeup|upper|group  Tiny 3: off|person|group|desk
  webcamctl hdr on|off|toggle
  webcamctl pantilt [<pan°> <tilt°>]     manual aim (tracking off; best when zoomed)
  webcamctl list                         connected OBSBOT cameras
  webcamctl info                         descriptor layout: units, vendor XU, supported controls
  webcamctl get [control ...]            read controls (all supported if none given)
  webcamctl set <control> <value>        write a standard control
  webcamctl xu get <selector>            hex dump of a vendor XU selector (read-only)
  webcamctl xu watch [selector]          poll a vendor selector (default 6), print byte changes

OPTIONS
  -c, --camera <n|name|serial>           choose camera (default: first)
  -i, --interval <seconds>               poll interval for `xu watch` (default 0.25)

CONTROLS
\(StandardControl.allCases.map { "  \($0.rawValue.padding(toLength: 24, withPad: " ", startingAt: 0)) \($0.summary)" }.joined(separator: "\n"))

EXAMPLES
  webcamctl set wb-auto 0 && webcamctl set wb-temperature 5000
  webcamctl -c "meet 2" get zoom brightness
"""

func fail(_ msg: String) -> Never {
    FileHandle.standardError.write("error: \(msg)\n".data(using: .utf8)!)
    exit(1)
}

func hex(_ b: [UInt8]) -> String {
    stride(from: 0, to: b.count, by: 16).map { off in
        let row = b[off..<min(off + 16, b.count)].map { String(format: "%02x", $0) }.joined(separator: " ")
        return String(format: "  %02d: ", off) + row
    }.joined(separator: "\n")
}

// --- argument parsing (no dependencies) ---
var args = Array(CommandLine.arguments.dropFirst())
var cameraQuery: String?
var interval = 0.25
var positional: [String] = []
while !args.isEmpty {
    let a = args.removeFirst()
    switch a {
    case "-c", "--camera":
        guard !args.isEmpty else { fail("\(a) needs a value") }
        cameraQuery = args.removeFirst()
    case "-i", "--interval":
        guard let v = args.first.flatMap(Double.init) else { fail("\(a) needs a number") }
        args.removeFirst(); interval = v
    case "-h", "--help", "help":
        print(usage); exit(0)
    default:
        positional.append(a)
    }
}
guard let command = positional.first else { print(usage); exit(0) }
let rest = Array(positional.dropFirst())

func control(_ name: String) -> StandardControl {
    guard let c = StandardControl(rawValue: name) else { fail("unknown control '\(name)' (see --help)") }
    return c
}

do {
    switch command {
    case "list":
        let cams = Obsbot.cameras()
        if cams.isEmpty { print("no OBSBOT cameras connected") }
        let names = Obsbot.displayNames(cams)
        for (i, cam) in cams.enumerated() {
            print("\(i + 1). \(names[i])\(cam.supportsAI ? "" : "  (standard controls only)")  [\(String(format: "%04x:%04x", cam.info.vendorID, cam.info.productID))]  serial \(cam.info.serial.isEmpty ? "-" : cam.info.serial)")
        }

    case "info":
        let cam = try Obsbot.camera(matching: cameraQuery)
        let l = cam.layout
        print("\(cam.modelName)  \(String(format: "%04x:%04x", cam.info.vendorID, cam.info.productID))")
        print("VideoControl interface: \(l.interfaceNumber)")
        if let ct = l.cameraTerminal { print("Camera terminal: unit \(ct.id)") }
        if let pu = l.processingUnit { print("Processing unit: unit \(pu.id)") }
        for xu in l.extensionUnits {
            print("Extension unit \(xu.id): {\(xu.guid)}  selectors \(xu.selectors.map(String.init).joined(separator: ","))")
        }
        let supported = StandardControl.allCases.filter(cam.supports)
        print("Standard controls: \(supported.map(\.rawValue).joined(separator: ", "))")

    case "get":
        let cam = try Obsbot.camera(matching: cameraQuery)
        let list = rest.isEmpty ? StandardControl.allCases.filter(cam.supports) : rest.map(control)
        for c in list {
            let name = c.rawValue.padding(toLength: 24, withPad: " ", startingAt: 0)
            do {
                let v = try cam.read(c)
                var line = "\(name) \(v.current)"
                if let lo = v.min, let hi = v.max { line += "   [\(lo)...\(hi)]" }
                if let d = v.defaultValue { line += "  default \(d)" }
                print(line)
            } catch {
                print("\(name) \(error)")
            }
        }

    case "set":
        guard rest.count == 2 else { fail("usage: webcamctl set <control> <value>") }
        let c = control(rest[0])
        guard let value = Int(rest[1]) else { fail("value must be an integer") }
        let cam = try Obsbot.camera(matching: cameraQuery)
        try cam.write(c, value)
        print("\(c.rawValue) = \(try cam.read(c).current)")

    case "status":
        let cam = try Obsbot.camera(matching: cameraQuery)
        let s = try cam.aiStatus()
        print("""
        \(cam.modelName)
        tracking   \(s.tracking ? "on" : "off")
        framing    \(s.framing.label)
        hdr        \(s.hdr ? "on" : "off")
        focus      \(s.faceFocus.map { $0 ? "face" : "global" } ?? "-")
        zoom       \(s.zoom)
        """)

    case "track":
        let cam = try Obsbot.camera(matching: cameraQuery)
        let arg = rest.first ?? "toggle"
        let on: Bool
        switch arg {
        case "on": on = true
        case "off": on = false
        case "toggle": on = try !cam.aiStatus().tracking
        default: fail("usage: webcamctl track on|off|toggle")
        }
        try cam.setTracking(on)
        print("tracking \(on ? "on" : "off")")

    case "frame":
        let cam = try Obsbot.camera(matching: cameraQuery)
        let modes = [Framing.off] + cam.framingModes
        guard let f = rest.first.flatMap(Framing.init(rawValue:)), modes.contains(f) else {
            fail("usage: webcamctl frame \(modes.map(\.rawValue).joined(separator: "|"))  (\(cam.modelName))")
        }
        try cam.setFraming(f)
        print("framing \(f.label)")

    case "hdr":
        let cam = try Obsbot.camera(matching: cameraQuery)
        let arg = rest.first ?? "toggle"
        let on: Bool
        switch arg {
        case "on": on = true
        case "off": on = false
        case "toggle": on = try !cam.aiStatus().hdr
        default: fail("usage: webcamctl hdr on|off|toggle")
        }
        try cam.setHDR(on)
        print("hdr \(on ? "on" : "off")")

    case "pantilt":
        let cam = try Obsbot.camera(matching: cameraQuery)
        if rest.count == 2, let p = Double(rest[0]), let t = Double(rest[1]) {
            try cam.setPanTilt(PanTilt(pan: p, tilt: t))
        } else if !rest.isEmpty {
            fail("usage: webcamctl pantilt [<pan°> <tilt°>]")
        }
        let pt = try cam.readPanTilt()
        let r = try cam.panTiltRange()
        print(String(format: "pan %.1f°  tilt %.1f°   [±%.0f°, step %.1f°]", pt.pan, pt.tilt, r.max.pan, r.step))

    case "xu":
        let cam = try Obsbot.camera(matching: cameraQuery)
        let sub = rest.first ?? "get"
        switch sub {
        case "get":
            guard rest.count >= 2, let sel = UInt8(rest[1]) else { fail("usage: webcamctl xu get <selector>") }
            let b = try cam.readVendor(selector: sel)
            print("selector \(sel), \(b.count) bytes:\n\(hex(b))")
        case "watch":
            let sel = rest.count >= 2 ? (UInt8(rest[1]) ?? 6) : 6
            var last = try cam.readVendor(selector: sel)
            print("watching selector \(sel) every \(interval)s — change settings in another app; Ctrl-C to stop")
            print(hex(last))
            setvbuf(stdout, nil, _IOLBF, 0)
            while true {
                Thread.sleep(forTimeInterval: interval)
                guard let now = try? cam.readVendor(selector: sel) else { continue }
                let diffs = zip(last.indices, zip(last, now)).filter { $0.1.0 != $0.1.1 }
                if !diffs.isEmpty {
                    let ts = ISO8601DateFormatter.string(from: Date(), timeZone: .current, formatOptions: [.withTime, .withColonSeparatorInTime])
                    let parts = diffs.map { String(format: "[%02d] %02x→%02x", $0.0, $0.1.0, $0.1.1) }
                    print("\(ts)  " + parts.joined(separator: "  "))
                    last = now
                }
            }
        case "set":
            // Raw vendor write, zero-padded to the device-reported length. For
            // protocol research only: send known command shapes, never fuzz.
            guard rest.count >= 3, let sel = UInt8(rest[1]) else { fail("usage: webcamctl xu set <selector> <hex bytes...>") }
            let bytes = rest.dropFirst(2).joined().replacingOccurrences(of: " ", with: "")
            guard bytes.count % 2 == 0, !bytes.isEmpty else { fail("hex bytes must be whole bytes, e.g. 01 01 01") }
            var payload: [UInt8] = []
            var idx = bytes.startIndex
            while idx < bytes.endIndex {
                let next = bytes.index(idx, offsetBy: 2)
                guard let v = UInt8(bytes[idx..<next], radix: 16) else { fail("bad hex '\(bytes[idx..<next])'") }
                payload.append(v); idx = next
            }
            try cam.writeVendor(selector: sel, payload: payload)
            print("wrote \(payload.count) bytes to selector \(sel)")
        default:
            fail("usage: webcamctl xu get <selector> | xu watch [selector] | xu set <selector> <hex...>")
        }

    default:
        fail("unknown command '\(command)' (see --help)")
    }
} catch {
    fail("\(error)")
}
