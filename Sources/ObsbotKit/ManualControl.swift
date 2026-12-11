import Foundation

/// Manual zoom/aim with AI tracking off. Shared by the menu app and Stream Deck.
///
/// The camera animates moves, so an immediate read returns the in-flight position,
/// and the Meets report pan with inverted sign. We therefore keep our own target while
/// the user is actively adjusting, and resync from the camera once it has been idle.
public final class ManualControl {
    public let device: UVCDevice
    public var aimStep: Double = 2      // degrees per nudge
    /// Zoom units per step: ~20 steps across the camera's range (Meet 2: 5, Meet SE: 1).
    public var zoomStep: Int { max(1, (zoomRange.upperBound - zoomRange.lowerBound) / 20) }

    private var aim = PanTilt(pan: 0, tilt: 0)
    private var zoom = 0
    private var zoomRange = 0...100
    private var aimRange: PanTiltRange?
    private var lastMove = Date.distantPast
    private let idleResync: TimeInterval = 1.0

    public init(device: UVCDevice) {
        self.device = device
        if let z = try? device.read(.zoom), let lo = z.min, let hi = z.max, lo < hi { zoomRange = lo...hi }
        aimRange = try? device.panTiltRange()
    }

    /// Keep the target inside the camera's range, so reversing after holding a key
    /// past the end responds at once.
    private func clamped(_ pt: PanTilt) -> PanTilt {
        guard let r = aimRange else { return pt }
        return PanTilt(pan: min(max(pt.pan, r.min.pan), r.max.pan), tilt: min(max(pt.tilt, r.min.tilt), r.max.tilt))
    }

    private func syncIfIdle() {
        guard Date().timeIntervalSince(lastMove) > idleResync else { return }
        if let pt = try? device.readPanTilt() {
            aim = PanTilt(pan: device.panReadbackInverted ? -pt.pan : pt.pan, tilt: pt.tilt)
        }
        if let z = try? device.read(.zoom) {
            zoom = z.current
            if let lo = z.min, let hi = z.max, lo < hi { zoomRange = lo...hi }
        }
    }

    /// Turn AI tracking off (if on), keeping the current shot.
    public func enterManual() throws {
        if device.supportsAI, try device.aiStatus().tracking {
            try device.setTracking(false)
            lastMove = .distantPast
        }
    }

    /// `speed` multiplies the step (Stream Deck accelerates while a key is held).
    public func nudge(pan dp: Double, tilt dt: Double, speed: Double = 1) throws {
        try enterManual()
        syncIfIdle()
        let panSign: Double = SharedSettings.panFollowsMirroredPreview ? -1 : 1
        aim = clamped(PanTilt(pan: aim.pan + dp * panSign * aimStep * speed, tilt: aim.tilt + dt * aimStep * speed))
        try device.setPanTilt(aim)
        lastMove = Date()
    }

    public func recenter() throws {
        try enterManual()
        aim = PanTilt(pan: 0, tilt: 0)
        try device.setPanTilt(aim)
        lastMove = Date()
    }

    /// Positive steps zoom in.
    public func zoom(by steps: Int) throws {
        try enterManual()
        syncIfIdle()
        zoom = min(max(zoom + steps * zoomStep, zoomRange.lowerBound), zoomRange.upperBound)
        try device.write(.zoom, zoom)
        lastMove = Date()
    }
}
