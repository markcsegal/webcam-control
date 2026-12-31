import Foundation
import ObsbotKit
import SwiftUI

/// Drives the menu bar UI. All USB I/O is short synchronous control transfers
/// (a few ms), so it runs on the main actor.
@MainActor
final class CameraModel: ObservableObject {
    struct CameraRef: Hashable, Identifiable {
        let id: String // persistent (serial-based) ID
        let name: String
    }

    @Published private(set) var cameras: [CameraRef] = []
    /// Remembered across launches (by serial, so changing USB ports is fine).
    @Published var selectedID: String? = SharedSettings.selectedCamera
    @Published private(set) var status: AIStatus?
    @Published private(set) var error: String?

    // Sliders / toggles (mirrors of camera state, written on change).
    @Published var zoom: Double = 0
    @Published var zoomRange: ClosedRange<Double> = 0...100
    @Published var wbAuto = true
    @Published var wbKelvin: Double = 5000
    @Published var wbRange: ClosedRange<Double> = 2000...10000
    @Published var brightness: Double = 50
    @Published var brightnessRange: ClosedRange<Double> = 0...100
    /// The camera has no auto brightness; "Auto" means the factory default.
    @Published var brightnessDefault: Double = 50
    /// UI state: slider hidden while brightness sits at its default.
    @Published var brightnessAuto = true
    @Published var focusAuto = true
    @Published var focus: Double = 0
    @Published var focusRange: ClosedRange<Double> = 0...100

    /// Manual zoom/aim logic shared with the Stream Deck plugin.
    private var manual: ManualControl?
    private var device: UVCDevice? {
        didSet { if device !== oldValue { manual = device.map(ManualControl.init) } }
    }

    @Published var panFollowsMirroredPreview = SharedSettings.panFollowsMirroredPreview {
        didSet { SharedSettings.panFollowsMirroredPreview = panFollowsMirroredPreview }
    }
    private var timer: Timer?
    private var lastWrite = Date.distantPast

    var tracking: Bool { status?.tracking ?? false }
    var hasCamera: Bool { device != nil }
    var cameraName: String {
        guard let d = device else { return "No camera" }
        return cameras.first(where: { $0.id == d.persistentID })?.name ?? d.modelName
    }

    /// Read camera state at launch so the panel opens at its final size.
    init() {
        SharedSettings.migrateIfNeeded()
        selectedID = SharedSettings.selectedCamera
        panFollowsMirroredPreview = SharedSettings.panFollowsMirroredPreview
        refreshCameras()
    }

    // MARK: lifecycle

    func start() {
        refreshCameras()
        timer?.invalidate()
        let t = Timer(timeInterval: 1.5, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.poll() }
        }
        // .common so it keeps firing while the panel is open and being clicked.
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    /// Cheap hot-plug check: count matching USB devices without opening them.
    private var lastUSBCount = -1
    private func usbCount() -> Int { Obsbot.vendorIDs.reduce(0) { $0 + UVCDevice.list(vendorID: $1).count } }

    func refreshCameras() {
        lastUSBCount = usbCount()
        let found = Obsbot.cameras()
        let names = Obsbot.displayNames(found)
        cameras = zip(found, names).map { CameraRef(id: $0.persistentID, name: $1) }
        device = found.first(where: { $0.persistentID == selectedID }) ?? found.first
        readAll()
    }

    func select(_ id: String) {
        selectedID = id
        SharedSettings.selectedCamera = id
        refreshCameras()
    }

    var aiSupported: Bool { device?.supportsAI ?? false }
    var framingModes: [Framing] { device?.framingModes ?? [] }
    var hdrSupported: Bool { device?.supportsHDR ?? false }
    /// Zoom stays user-controlled during AI tracking (Tiny 3), so show it in AI mode too.
    var zoomInAIMode: Bool { device?.aiProtocol.map { !$0.aiControlsZoom } ?? false }
    var currentID: String { device?.persistentID ?? "" }

    private var stillConnected: Bool {
        guard let d = device else { return false }
        return UVCDevice.list(vendorID: d.info.vendorID).contains { $0.locationID == d.info.locationID }
    }

    /// Periodic sync so changes made elsewhere (Stream Deck, CLI) show up.
    /// Skipped briefly after our own writes so sliders don't jump mid-drag.
    private func poll() {
        guard Date().timeIntervalSince(lastWrite) > 2 else { return }
        if !stillConnected || usbCount() != lastUSBCount { refreshCameras(); return }
        readAll()
    }

    private func readAll() {
        guard let d = device else { status = nil; return }
        do {
            status = d.supportsAI ? try d.aiStatus() : nil
            if let z = try? d.read(.zoom) {
                zoom = Double(z.current)
                if let lo = z.min, let hi = z.max, lo < hi { zoomRange = Double(lo)...Double(hi) }
            }
            if let a = try? d.read(.whiteBalanceAuto) { wbAuto = a.current != 0 }
            if let k = try? d.read(.whiteBalance) {
                wbKelvin = Double(k.current)
                if let lo = k.min, let hi = k.max, lo < hi { wbRange = Double(lo)...Double(hi) }
            }
            if let b = try? d.read(.brightness) {
                brightness = Double(b.current)
                if let lo = b.min, let hi = b.max, lo < hi { brightnessRange = Double(lo)...Double(hi) }
                if let d = b.defaultValue { brightnessDefault = Double(d) }
                if brightness != brightnessDefault { brightnessAuto = false }
            }
            if let a = try? d.read(.focusAuto) { focusAuto = a.current != 0 }
            if let f = try? d.read(.focus) {
                focus = Double(f.current)
                if let lo = f.min, let hi = f.max, lo < hi { focusRange = Double(lo)...Double(hi) }
            }
            error = nil
        } catch {
            self.error = "\(error)"
        }
    }

    private func perform(_ what: String, _ body: (UVCDevice) throws -> Void) {
        guard let d = device else { error = "No OBSBOT camera connected"; return }
        do {
            try body(d)
            lastWrite = Date()
            error = nil
        } catch {
            self.error = "\(what): \(error)"
        }
    }

    // MARK: AI

    func setTracking(_ on: Bool) {
        perform("Tracking") { try $0.setTracking(on) }
        status = try? device?.aiStatus()
    }

    /// Choosing a framing mode always means "track me like this".
    func setFraming(_ f: Framing) {
        perform("Framing") { d in
            try d.setFraming(f)
            if f != .off, d.aiProtocol == .meet, try d.aiStatus().framing == .off { try d.setTracking(true) }
        }
        status = try? device?.aiStatus()
    }

    func setHDR(_ on: Bool) {
        perform("HDR") { try $0.setHDR(on) }
        status = try? device?.aiStatus()
    }

    // MARK: manual framing

    /// Stop tracking and hold the current shot, ready for manual zoom/aim.
    func holdFraming() {
        perform("Hold") { _ in try manual?.enterManual() }
        status = try? device?.aiStatus()
    }

    func nudge(pan dp: Double, tilt dt: Double) {
        perform("Aim") { _ in try manual?.nudge(pan: dp, tilt: dt) }
        if tracking { status = try? device?.aiStatus() }
    }

    func recenter() {
        perform("Aim") { _ in try manual?.recenter() }
        if tracking { status = try? device?.aiStatus() }
    }

    func applyZoom() {
        perform("Zoom") { try $0.write(.zoom, Int(zoom.rounded())) }
    }

    // MARK: image

    func setWBAuto(_ on: Bool) {
        wbAuto = on
        perform("White balance") { try $0.write(.whiteBalanceAuto, on ? 1 : 0) }
        if !on { applyKelvin() }
    }

    func applyKelvin() {
        perform("White balance") { d in
            if wbAuto { try d.write(.whiteBalanceAuto, 0); wbAuto = false }
            try d.write(.whiteBalance, Int((wbKelvin / 100).rounded() * 100))
        }
    }

    func setBrightnessAuto(_ on: Bool) {
        brightnessAuto = on
        if on {
            brightness = brightnessDefault
            applyBrightness()
        }
    }

    func applyBrightness() {
        perform("Brightness") { try $0.write(.brightness, Int(brightness.rounded())) }
    }

    var focusSupported: Bool { device.map { $0.supports(.focusAuto) && $0.supports(.focus) } ?? false }

    /// Turning auto off keeps the lens where autofocus left it.
    func setFocusAuto(_ on: Bool) {
        focusAuto = on
        perform("Focus") { d in
            try d.write(.focusAuto, on ? 1 : 0)
            if !on { focus = Double(try d.read(.focus).current) }
        }
    }

    func applyFocus() {
        perform("Focus") { try $0.write(.focus, Int(focus.rounded())) }
    }
}
