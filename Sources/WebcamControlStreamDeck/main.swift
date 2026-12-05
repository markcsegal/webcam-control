import CoreGraphics
import Foundation
import ObsbotKit

// Webcam Control — Stream Deck plugin (native; speaks the Stream Deck WebSocket
// protocol directly, no SDK or Node runtime).
//
// Launch modes:
//   (by Stream Deck)  -port N -pluginUUID X -registerEvent E -info JSON
//   --render-icons <dir>   write the static manifest PNGs and exit

let pluginID = "local.webcam-control.streamdeck"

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
    ]
    for (name, glyph) in actions {
        write("action-\(name)", glyph, 20, bg: nil)     // action list
        write("key-\(name)", glyph, 72, bg: Icons.keyBackground) // default key image
    }
    print("icons written to \(dir.path)")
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
    private var lastStatus: AIStatus?
    private var repeaters: [String: Timer] = [:]
    private var holdTimers: [String: Timer] = [:]
    private var heldLong: Set<String> = []
    private var poller: Timer?

    /// Order the AI key cycles through.
    private let cycle: [Framing] = [.closeUp, .upperBody, .group]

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
            let wanted = UserDefaults(suiteName: "local.webcam-control")?.string(forKey: "selectedCamera")
            if wanted == nil || wanted == d.persistentID { return d }
        }
        let all = Obsbot.cameras()
        let wanted = UserDefaults(suiteName: "local.webcam-control")?.string(forKey: "selectedCamera")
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
            lastStatus = nil // force a redraw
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
        case "aim-up": repeating(ctx) { try $0.nudge(pan: 0, tilt: 1) }
        case "aim-down": repeating(ctx) { try $0.nudge(pan: 0, tilt: -1) }
        case "aim-left": repeating(ctx) { try $0.nudge(pan: -1, tilt: 0) }
        case "aim-right": repeating(ctx) { try $0.nudge(pan: 1, tilt: 0) }
        case "zoom-in": repeating(ctx) { try $0.zoom(by: 1) }
        case "zoom-out": repeating(ctx) { try $0.zoom(by: -1) }
        case "zoom-tap-hold":
            // Tap = zoom in one step; hold = keep zooming out.
            heldLong.remove(ctx)
            holdTimers[ctx] = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: false) { [weak self] _ in
                guard let self else { return }
                self.heldLong.insert(ctx)
                self.repeating(ctx, delay: 0) { try $0.zoom(by: -1) }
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
        if action.hasPrefix("aim-") || action.hasPrefix("zoom") { refreshSoon() }
    }

    private func run(_ ctx: String, _ body: (UVCDevice, ManualControl) throws -> Void) {
        guard let d = camera(), let m = manual else { alert(ctx); return }
        do { try body(d, m) } catch { alert(ctx) }
    }

    /// Fire once now, then repeat while the key is held.
    private func repeating(_ ctx: String, delay: TimeInterval = 0.35, _ step: @escaping (ManualControl) throws -> Void) {
        stopRepeat(ctx)
        run(ctx) { _, m in try step(m) }
        let start = Timer(timeInterval: delay, repeats: false) { [weak self] _ in
            guard let self else { return }
            self.repeaters[ctx] = Timer.scheduledTimer(withTimeInterval: 0.12, repeats: true) { [weak self] _ in
                self?.run(ctx) { _, m in try step(m) }
            }
        }
        RunLoop.main.add(start, forMode: .common)
        repeaters[ctx] = start
    }

    private func stopRepeat(_ ctx: String) {
        repeaters.removeValue(forKey: ctx)?.invalidate()
        holdTimers.removeValue(forKey: ctx)?.invalidate()
    }

    private func alert(_ ctx: String) { send(["event": "showAlert", "context": ctx]) }

    // MARK: key images

    private func refreshSoon() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in self?.lastStatus = nil; self?.poll() }
    }

    private func poll() {
        let stateful = contexts.filter { $0.value == "ai-framing" || $0.value == "manual" }
        guard !stateful.isEmpty else { return }
        let s = status()
        guard s != lastStatus || lastStatus == nil else { return }
        lastStatus = s
        for (ctx, action) in stateful { render(ctx, action, s) }
    }

    private func render(_ ctx: String, _ action: String, _ s: AIStatus?) {
        let png: Data
        var title = ""
        switch action {
        case "ai-framing":
            guard let s else {
                png = Icons.png(.aiOff, size: 144, background: Icons.keyBackground, foreground: Icons.dim)
                title = "No AI"
                break
            }
            switch (s.tracking, s.framing) {
            case (true, .closeUp): png = Icons.png(.closeUp, size: 144, background: Icons.aiBackground); title = "Close-up"
            case (true, .upperBody): png = Icons.png(.upperBody, size: 144, background: Icons.aiBackground); title = "Upper body"
            case (true, .group): png = Icons.png(.group, size: 144, background: Icons.aiBackground); title = "Group"
            default: png = Icons.png(.aiOff, size: 144, background: Icons.keyBackground, foreground: Icons.dim); title = "AI off"
            }
        case "manual":
            let isManual = !(s?.tracking ?? false)
            png = Icons.png(.manual, size: 144, background: isManual ? Icons.manualBackground : Icons.keyBackground)
            title = "Manual"
        default:
            return
        }
        send(["event": "setImage", "context": ctx, "payload": ["image": Icons.dataURL(png), "target": 0]])
        send(["event": "setTitle", "context": ctx, "payload": ["title": title, "target": 0]])
    }
}

let plugin = Plugin(port: port)
plugin.start(uuid: uuid, registerEvent: registerEvent)
RunLoop.main.run()
