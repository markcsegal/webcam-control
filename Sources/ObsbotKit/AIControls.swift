import Foundation

/// OBSBOT AI features via the vendor extension unit, selector 6.
/// Command format (shared with Meet 4K): [param, nbytes, data...], zero-padded.
/// Status is read back from the same selector. See docs/PROTOCOL.md.
public enum Framing: String, CaseIterable, Sendable {
    case off
    case group
    case closeUp = "closeup"
    case upperBody = "upper"

    public var label: String {
        switch self {
        case .off: return "Off"
        case .group: return "Group"
        case .closeUp: return "Close-up"
        case .upperBody: return "Upper body"
        }
    }
}

public struct AIStatus: Sendable, Equatable {
    public let framing: Framing
    public let hdr: Bool
    public let faceFocus: Bool
    public let zoom: Int

    public var tracking: Bool { framing != .off }
}

extension UVCDevice {
    static let aiSelector: UInt8 = 6

    private func requireAI() throws {
        guard supportsAI else {
            throw UVCError.unsupported("AI controls on \(modelName) (vendor commands not verified for this model)")
        }
    }

    public func aiStatus() throws -> AIStatus {
        try requireAI()
        let b = try readVendor(selector: Self.aiSelector)
        guard b.count >= 33 else { throw UVCError.unsupported("short status block") }
        let framing: Framing
        switch (b[24], b[28]) {
        case (0x00, 0xff): framing = .group
        case (0x01, 0x00): framing = .closeUp
        case (0x01, 0x01): framing = .upperBody
        default: framing = .off
        }
        return AIStatus(framing: framing, hdr: b[6] != 0, faceFocus: b[13] != 0, zoom: Int(b[4]))
    }

    /// Tracking on resumes the camera's last framing mode.
    public func setTracking(_ on: Bool) throws {
        try requireAI()
        try writeVendor(selector: Self.aiSelector, payload: [0x00, 0x01, on ? 0x02 : 0x00])
    }

    public func setFraming(_ f: Framing) throws {
        try requireAI()
        switch f {
        case .off: try setTracking(false)
        case .group: try writeVendor(selector: Self.aiSelector, payload: [0x0d, 0x02, 0x00, 0xff])
        case .closeUp: try writeVendor(selector: Self.aiSelector, payload: [0x0d, 0x02, 0x01, 0x00])
        case .upperBody: try writeVendor(selector: Self.aiSelector, payload: [0x0d, 0x02, 0x01, 0x01])
        }
    }

    public func setHDR(_ on: Bool) throws {
        try requireAI()
        try writeVendor(selector: Self.aiSelector, payload: [0x01, 0x01, on ? 0x01 : 0x00])
    }
}
