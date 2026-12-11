import CoreGraphics
import Foundation
import ObsbotKit

// Webcam Control — Stream Deck plugin (native; speaks the Stream Deck WebSocket
// protocol directly, no SDK or Node runtime).
//
// Launch modes:
//   (by Stream Deck)  -port N -pluginUUID X -registerEvent E -info JSON
//   --render-icons <dir>   write the static manifest PNGs and exit

let pluginID = "io.github.markcsegal.webcam-control.streamdeck"

// MARK: static icon export

let argv = CommandLine.arguments
if let i = argv.firstIndex(of: "--render-icons"), i + 1 < argv.count {
    let dir = URL(fileURLWithPath: argv[i + 1])
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    func write(_ name: String, _ glyph: Glyph, _ size: Int, bg: CGColor?) {
        try! Icons.png(glyph, size: size, background: bg).write(to: dir.appendingPathComponent(name + ".png"))
        try! Icons.png(glyph, size: size * 2, background: bg).write(to: dir.appendingPathComponent(name + "@2x.png"))
    }
    write("plugin", .camera, 256, bg: Icons.keyBackground)
    write("category", .camera, 28, bg: nil)
    let actions: [(String, Glyph)] = [
        ("ai-framing", .upperBody), ("manual", .manual), ("aim-up", .up), ("aim-down", .down),
        ("aim-left", .left), ("aim-right", .right), ("zoom-in", .zoomIn), ("zoom-out", .zoomOut),
        ("zoom-tap-hold", .zoomTapHold), ("center", .center),
        ("hdr", .hdr), ("wb-auto", .awb), ("wb-warmer", .warmer), ("wb-cooler", .cooler),
        ("brightness-up", .brightUp), ("brightness-down", .brightDown), ("brightness-reset", .brightReset),
    ]
    for (name, glyph) in actions {
        write("action-\(name)", glyph, 20, bg: nil)     // action list
        write("key-\(name)", glyph, 72, bg: Icons.keyBackground) // default key image
    }
    print("icons written to \(dir.path)")
    exit(0)
}

// Dev aid: render live-state key images to check label fit.
if let i = argv.firstIndex(of: "--preview"), i + 1 < argv.count {
    let dir = URL(fileURLWithPath: argv[i + 1])
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let samples: [(String, Glyph, CGColor, CGColor, String)] = [
        ("1", .closeUp, Icons.aiBackground, Icons.white, "Close-up"),
        ("2", .upperBody, Icons.aiBackground, Icons.white, "Upper body"),
        ("3", .group, Icons.aiBackground, Icons.white, "Group"),
        ("3d", .desk, Icons.aiBackground, Icons.white, "Desk"),
        ("4", .aiOff, Icons.keyBackground, Icons.dim, "AI off"),
        ("5", .manual, Icons.manualBackground, Icons.white, "Manual"),
        ("6", .hdr, Icons.onBackground, Icons.white, "On"),
        ("7", .awb, Icons.keyBackground, Icons.white, "4700K"),
        ("8", .warmer, Icons.keyBackground, Icons.white, "4900K"),
        ("9", .cooler, Icons.keyBackground, Icons.white, "Auto"),
        ("10", .brightReset, Icons.keyBackground, Icons.white, "Reset 50"),
        ("11", .manual, Icons.keyBackground, Icons.white, "Manual"),
    ]
    for (n, g, bg, fg, l) in samples {
        try! Icons.png(g, size: 144, background: bg, foreground: fg, label: l).write(to: dir.appendingPathComponent("p\(n).png"))
    }
    exit(0)
}

// MARK: Stream Deck connection

func arg(_ name: String) -> String? {
    guard let i = argv.firstIndex(of: name), i + 1 < argv.count else { return nil }
    return argv[i + 1]
}

guard let port = arg("-port"), let uuid = arg("-pluginUUID"), let registerEvent = arg("-registerEvent") else {
    FileHandle.standardError.write("Run by Stream Deck, or with --render-icons <dir>\n".data(using: .utf8)!)
    exit(2)
}

final class Plugin {
    private let socket: URLSessionWebSocketTask
    private var contexts: [String: String] = [:] // context -> action short name
    private var device: UVCDevice?
    private var manual: ManualControl?
    struct DeckState: Equatable {
        var ai: AIStatus?
        var hdrSupported = false
        var wbAuto: Bool?
        var kelvin: Int?
        var brightness: Int?
    }
    private var lastState: DeckState?
    private var repeatStarted: [String: Date] = [:]
    private static let statefulActions: Set<String> = [
        "ai-framing", "manual", "hdr", "wb-auto", "wb-warmer", "wb-cooler",
        "brightness-up", "brightness-down", "brightness-reset",
    ]
    private var repeaters: [String: Timer] = [:]
    private var holdTimers: [String: Timer] = [:]
    private var heldLong: Set<String> = []
    private var poller: Timer?

    /// Order the AI key cycles through.

    init(port: String) {
        socket = URLSession.shared.webSocketTask(with: URL(string: "ws://127.0.0.1:\(port)")!)
    }

    func start(uuid: String, registerEvent: String) {
        socket.resume()
        send(["event": registerEvent, "uuid": uuid])
        receive()
        poller = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in self?.poll() }
    }

    // MARK: socket

    private func send(_ obj: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: obj),
              let text = String(data: data, encoding: .utf8) else { return }
        socket.send(.string(text)) { _ in }
    }

    private func receive() {
        socket.receive { [weak self] result in
            switch result {
            case .success(let message):
                var data: Data?
                switch message {
                case .string(let s): data = s.data(using: .utf8)
                case .data(let d): data = d
                @unknown default: break
                }
                if let d = data, let obj = try? JSONSerialization.jsonObject(with: d) as? [String: Any] {
                    DispatchQueue.main.async { self?.handle(obj) }
                }
                self?.receive()
            case .failure:
                exit(0) // Stream Deck went away
            }
        }
    }

    // MARK: camera

    /// Follows the camera selected in the menu bar app, else the first one.
    private func camera() -> UVCDevice? {
        if let d = device, UVCDevice.list(vendorID: d.info.vendorID).contains(where: { $0.locationID == d.info.locationID }) {
            let wanted = SharedSettings.selectedCamera
            if wanted == nil || wanted == d.persistentID { return d }
        }
        let all = Obsbot.cameras()
        let wanted = SharedSettings.selectedCamera
        device = all.first(where: { $0.persistentID == wanted }) ?? all.first
        manual = device.map(ManualControl.init)
        return device
    }

    private func status() -> AIStatus? {
        guard let d = camera(), d.supportsAI else { return nil }
        return try? d.aiStatus()
    }

    // MARK: events

    private func short(_ action: String) -> String {
        action.hasPrefix(pluginID + ".") ? String(action.dropFirst(pluginID.count + 1)) : action
    }

    private func handle(_ msg: [String: Any]) {
        guard let event = msg["event"] as? String else { return }
        let ctx = msg["context"] as? String ?? ""
        let action = short(msg["action"] as? String ?? "")
        switch event {
        case "willAppear":
            contexts[ctx] = action
            lastState = nil // force a redraw
            poll()
        case "willDisappear":
            contexts[ctx] = nil
            stopRepeat(ctx)
        case "keyDown": keyDown(ctx, action)
        case "keyUp": keyUp(ctx, action)
        default: break
        }
    }

    private func keyDown(_ ctx: String, _ action: String) {
        switch action {
        case "ai-framing":
            run(ctx) { d, _ in
                guard d.supportsAI else { throw UVCError.unsupported("AI on \(d.modelName)") }
                let s = try d.aiStatus()
                if !s.tracking {
                    try d.setTracking(true) // resume last mode
                } else {
                    let cycle = d.framingModes
                    let i = cycle.firstIndex(of: s.framing) ?? -1
                    try d.setFraming(cycle[(i + 1) % cycle.count])
                }
            }
            refreshSoon()
        case "manual":
            run(ctx) { _, m in try m.enterManual() }
            refreshSoon()
        case "center":
            run(ctx) { _, m in try m.recenter() }
        case "aim-up": repeating(ctx) { m, v in try m.nudge(pan: 0, tilt: 1, speed: v) }
        case "aim-down": repeating(ctx) { m, v in try m.nudge(pan: 0, tilt: -1, speed: v) }
        case "aim-left": repeating(ctx) { m, v in try m.nudge(pan: -1, tilt: 0, speed: v) }
        case "aim-right": repeating(ctx) { m, v in try m.nudge(pan: 1, tilt: 0, speed: v) }
        case "zoom-in": repeating(ctx) { m, v in try m.zoom(by: Int(v.rounded())) }
        case "zoom-out": repeating(ctx) { m, v in try m.zoom(by: -Int(v.rounded())) }
        case "hdr":
            run(ctx) { d, _ in try d.setHDR(!(try d.aiStatus().hdr)) }
            refreshSoon()
        case "wb-auto":
            run(ctx) { d, _ in try d.write(.whiteBalanceAuto, try d.read(.whiteBalanceAuto).current == 0 ? 1 : 0) }
            refreshSoon()
        case "wb-warmer": repeating(ctx) { [weak self] _, _ in try self?.stepKelvin(+200) }
        case "wb-cooler": repeating(ctx) { [weak self] _, _ in try self?.stepKelvin(-200) }
        case "brightness-up": repeating(ctx) { [weak self] _, _ in try self?.stepBrightness(+5) }
        case "brightness-down": repeating(ctx) { [weak self] _, _ in try self?.stepBrightness(-5) }
        case "brightness-reset":
            run(ctx) { d, _ in
                if let def = try d.read(.brightness).defaultValue { try d.write(.brightness, def) }
            }
            refreshSoon()
        case "zoom-tap-hold":
            // Tap = zoom in one step; hold = keep zooming out.
            heldLong.remove(ctx)
            holdTimers[ctx] = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: false) { [weak self] _ in
                guard let self else { return }
                self.heldLong.insert(ctx)
                self.repeating(ctx, delay: 0) { m, v in try m.zoom(by: -Int(v.rounded())) }
            }
        default: break
        }
    }

    private func keyUp(_ ctx: String, _ action: String) {
        if action == "zoom-tap-hold" {
            holdTimers.removeValue(forKey: ctx)?.invalidate()
            if !heldLong.contains(ctx) { run(ctx) { _, m in try m.zoom(by: 1) } }
        }
        stopRepeat(ctx)
        if action.hasPrefix("aim-") || action.hasPrefix("zoom") || action.hasPrefix("wb-") || action.hasPrefix("brightness") {
            refreshSoon()
        }
    }

    private func run(_ ctx: String, _ body: (UVCDevice, ManualControl) throws -> Void) {
        guard let d = camera(), let m = manual else { alert(ctx); return }
        do { try body(d, m) } catch { alert(ctx) }
    }

    /// Fire once now, then repeat while held. The closure gets a speed factor
    /// that ramps from 1 to 3 over the first second of holding.
    private func repeating(_ ctx: String, delay: TimeInterval = 0.25,
                           _ step: @escaping (ManualControl, Double) throws -> Void) {
        stopRepeat(ctx)
        run(ctx) { _, m in try step(m, 1) }
        let start = Timer(timeInterval: delay, repeats: false) { [weak self] _ in
            guard let self else { return }
            self.repeatStarted[ctx] = Date()
            self.repeaters[ctx] = Timer.scheduledTimer(withTimeInterval: 0.08, repeats: true) { [weak self] _ in
                guard let self else { return }
                let held = Date().timeIntervalSince(self.repeatStarted[ctx] ?? Date())
                let speed = min(1 + held * 2, 3)
                self.run(ctx) { _, m in try step(m, speed) }
            }
        }
        RunLoop.main.add(start, forMode: .common)
        repeaters[ctx] = start
    }

    private func stepKelvin(_ delta: Int) throws {
        guard let d = camera() else { return }
        let k = try d.read(.whiteBalance)
        if try d.read(.whiteBalanceAuto).current != 0 { try d.write(.whiteBalanceAuto, 0) }
        let lo = k.min ?? 2000, hi = k.max ?? 10000
        try d.write(.whiteBalance, min(max(k.current + delta, lo), hi))
    }

    private func stepBrightness(_ delta: Int) throws {
        guard let d = camera() else { return }
        let b = try d.read(.brightness)
        try d.write(.brightness, min(max(b.current + delta, b.min ?? 0), b.max ?? 100))
    }

    private func stopRepeat(_ ctx: String) {
        repeatStarted[ctx] = nil
        repeaters.removeValue(forKey: ctx)?.invalidate()
        holdTimers.removeValue(forKey: ctx)?.invalidate()
    }

    private func alert(_ ctx: String) { send(["event": "showAlert", "context": ctx]) }

    // MARK: key images

    private func refreshSoon() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in self?.lastState = nil; self?.poll() }
    }

    private func readState(for actions: Set<String>) -> DeckState {
        var st = DeckState()
        guard let d = camera() else { return st }
        if actions.contains(where: { $0 == "ai-framing" || $0 == "manual" || $0 == "hdr" }), d.supportsAI {
            st.ai = try? d.aiStatus()
            st.hdrSupported = d.supportsHDR
        }
        if actions.contains(where: { $0.hasPrefix("wb-") }) {
            st.wbAuto = (try? d.read(.whiteBalanceAuto)).map { $0.current != 0 }
            st.kelvin = (try? d.read(.whiteBalance))?.current
        }
        if actions.contains(where: { $0.hasPrefix("brightness") }) {
            st.brightness = (try? d.read(.brightness))?.current
        }
        return st
    }

    private func poll() {
        let stateful = contexts.filter { Self.statefulActions.contains($0.value) }
        guard !stateful.isEmpty else { return }
        let st = readState(for: Set(stateful.values))
        guard st != lastState else { return }
        lastState = st
        for (ctx, action) in stateful { render(ctx, action, st) }
    }

    private func render(_ ctx: String, _ action: String, _ st: DeckState) {
        let bg = Icons.keyBackground
        let png: Data
        switch action {
        case "ai-framing":
            if let s = st.ai, s.tracking {
                let g: Glyph = s.framing == .closeUp ? .closeUp : s.framing == .group ? .group
                    : s.framing == .desk ? .desk : .upperBody
                png = Icons.png(g, size: 144, background: Icons.aiBackground, label: s.framing.label)
            } else {
                png = Icons.png(.aiOff, size: 144, background: bg, foreground: Icons.dim,
                                label: st.ai == nil ? "No AI" : "AI off")
            }
        case "manual":
            let isManual = !(st.ai?.tracking ?? false)
            png = Icons.png(.manual, size: 144, background: isManual ? Icons.manualBackground : bg, label: "Manual")
        case "hdr":
            let on = st.hdrSupported && (st.ai?.hdr ?? false)
            png = Icons.png(.hdr, size: 144, background: on ? Icons.onBackground : bg,
                            label: st.hdrSupported && st.ai != nil ? (on ? "On" : "Off") : "N/A")
        case "wb-auto":
            let auto = st.wbAuto ?? true
            png = Icons.png(.awb, size: 144, background: auto ? Icons.onBackground : bg,
                            label: auto ? "Auto" : "\(st.kelvin ?? 0)K")
        case "wb-warmer", "wb-cooler":
            let label = (st.wbAuto ?? true) ? "Auto" : "\(st.kelvin ?? 0)K"
            png = Icons.png(action == "wb-warmer" ? .warmer : .cooler, size: 144, background: bg, label: label)
        case "brightness-up", "brightness-down", "brightness-reset":
            let g: Glyph = action == "brightness-up" ? .brightUp : action == "brightness-down" ? .brightDown : .brightReset
            let v = st.brightness.map(String.init) ?? "–"
            png = Icons.png(g, size: 144, background: bg, label: action == "brightness-reset" ? "Reset \(v)" : v)
        default:
            return
        }
        send(["event": "setImage", "context": ctx, "payload": ["image": Icons.dataURL(png), "target": 0]])
        send(["event": "setTitle", "context": ctx, "payload": ["title": "", "target": 0]])
    }
}

let plugin = Plugin(port: port)
plugin.start(uuid: uuid, registerEvent: registerEvent)
RunLoop.main.run()
