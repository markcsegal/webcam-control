import Foundation

/// OBSBOT AI features via the vendor extension unit, selector 6.
/// Command format: [param, nbytes, data...], zero-padded to 60 bytes.
/// Status is read back from the same selector. See docs/PROTOCOL.md.
public enum Framing: String, CaseIterable, Sendable {
    case off
    case person
    case group
    case desk
    case closeUp = "closeup"
    case upperBody = "upper"

    public var label: String {
        switch self {
        case .off: return "Off"
        case .person: return "Person"
        case .group: return "Group"
        case .desk: return "Desk"
        case .closeUp: return "Close-up"
        case .upperBody: return "Upper body"
        }
    }
}

/// Vendor command dialects, both on XU selector 6 with the same framing.
public enum AIProtocol: Sendable {
    /// Meet 2, Meet SE: tracking `00 01 {00|02}`, framing `0d 02 ..`.
    case meet
    /// Tiny 3 (Tiny 2 command set): AI mode `16 02 <mode> <sub>`.
    case tiny

    /// Framing modes this dialect offers, in cycling order.
    public var framingModes: [Framing] {
        switch self {
        case .meet: return [.closeUp, .upperBody, .group]
        // Upper body / close-up (16 02 02 01|02) read back but change nothing on the Tiny 3.
        case .tiny: return [.person, .group, .desk]
        }
    }

    /// Meet AI framing drives the zoom; Tiny 3 tracking moves the gimbal and leaves zoom alone.
    public var aiControlsZoom: Bool { self == .meet }

    /// HDR via `01 01 {0|1}`. Off on the Tiny 3: the command works, but an AI command
    /// sent too soon after an HDR change (tracking on or off, window unknown, >10 s
    /// seen) wedges the camera at status 06 until it sleeps (docs/PROTOCOL.md).
    /// Retest after firmware updates.
    public var supportsHDR: Bool { self == .meet }
}

public struct AIStatus: Sendable, Equatable {
    public let framing: Framing
    public let hdr: Bool
    /// Autofocus area, face (true) or global. Only mapped on the Meets.
    public let faceFocus: Bool?
    public let zoom: Int

    public var tracking: Bool { framing != .off }
}

extension UVCDevice {
    static let aiSelector: UInt8 = 6

    private func requireAI() throws -> AIProtocol {
        guard let p = aiProtocol else {
            throw UVCError.unsupported("AI controls on \(modelName) (vendor commands not verified for this model)")
        }
        return p
    }

    /// Tiny 3: status byte 24 reads 06 for ~1–3 s while a mode change is in progress.
    /// Wait for it to settle so commands don't overlap a transition.
    private func waitForTinySettle(timeout: TimeInterval = 2.5) {
        let deadline = Date().addingTimeInterval(timeout)
        while let b = try? readVendor(selector: Self.aiSelector), b.count > 24, b[24] == 0x06, Date() < deadline {
            Thread.sleep(forTimeInterval: 0.15)
        }
    }

    /// Send an AI-selector command, after the Tiny 3 has settled.
    private func sendAI(_ p: AIProtocol, _ payload: [UInt8]) throws {
        if p == .tiny { waitForTinySettle() }
        try writeVendor(selector: Self.aiSelector, payload: payload)
    }

    /// True if HDR can be switched from here (see AIProtocol.supportsHDR).
    public var supportsHDR: Bool { aiProtocol?.supportsHDR ?? false }

    /// The mode `setTracking(true)` resumes (Tiny 3; the Meets track it themselves).
    public var resumeFraming: Framing {
        let last = SharedSettings.lastFraming(for: persistentID)
        return last.flatMap { framingModes.contains($0) ? $0 : nil } ?? framingModes.first ?? .off
    }

    /// Framing modes for this camera (empty without verified AI).
    public var framingModes: [Framing] { aiProtocol?.framingModes ?? [] }

    public func aiStatus() throws -> AIStatus {
        let p = try requireAI()
        let b = try readVendor(selector: Self.aiSelector)
        guard b.count >= 33 else { throw UVCError.unsupported("short status block") }
        let framing: Framing
        switch p {
        case .meet:
            switch (b[24], b[28]) {
            case (0x00, 0xff): framing = .group
            case (0x01, 0x00): framing = .closeUp
            case (0x01, 0x01): framing = .upperBody
            default: framing = .off
            }
        case .tiny:
            // Other modes (hand, desk, ...) count as tracking.
            let reported: Framing
            switch b[24] {
            case 0x00: reported = .off
            case 0x01: reported = .group
            case 0x05: reported = .desk
            default: reported = .person
            }
            // After a command the status lags: the old mode, then 06 for ~1–3 s. Report
            // the requested mode meanwhile (06 at any time, otherwise for 4 s).
            if let req = SharedSettings.requestedFraming(for: persistentID),
               b[24] == 0x06 || Date().timeIntervalSince(req.at) < 4 {
                framing = req.framing
            } else {
                framing = reported
            }
        }
        return AIStatus(framing: framing, hdr: b[6] != 0, faceFocus: p == .meet ? b[13] != 0 : nil, zoom: Int(b[4]))
    }

    /// Tracking on resumes the last framing mode: the Meets remember it themselves,
    /// for the Tiny 3 we remember it (SharedSettings), defaulting to Person.
    public func setTracking(_ on: Bool) throws {
        switch try requireAI() {
        case .meet:
            try sendAI(.meet, [0x00, 0x01, on ? 0x02 : 0x00])
        case .tiny:
            if on {
                try setFraming(resumeFraming)
            } else {
                if let s = try? aiStatus(), s.tracking { SharedSettings.setLastFraming(s.framing, for: persistentID) }
                try sendAI(.tiny, [0x16, 0x02, 0x00, 0x00])
                SharedSettings.setRequestedFraming(.off, for: persistentID)
            }
        }
    }

    /// Choosing a framing mode starts tracking in that mode.
    public func setFraming(_ f: Framing) throws {
        let p = try requireAI()
        if f == .off { return try setTracking(false) }
        guard p.framingModes.contains(f) else { throw UVCError.unsupported("\(f.label) framing on \(modelName)") }
        let payload: [UInt8]
        switch (p, f) {
        case (.meet, .group): payload = [0x0d, 0x02, 0x00, 0xff]
        case (.meet, .closeUp): payload = [0x0d, 0x02, 0x01, 0x00]
        case (.meet, .upperBody): payload = [0x0d, 0x02, 0x01, 0x01]
        case (.tiny, .person): payload = [0x16, 0x02, 0x02, 0x00]
        case (.tiny, .group): payload = [0x16, 0x02, 0x01, 0x00]
        case (.tiny, .desk): payload = [0x16, 0x02, 0x05, 0x00]
        default: throw UVCError.unsupported("\(f.label) framing on \(modelName)")
        }
        try sendAI(p, payload)
        if p == .tiny {
            SharedSettings.setLastFraming(f, for: persistentID)
            SharedSettings.setRequestedFraming(f, for: persistentID)
        }
    }

    public func setHDR(_ on: Bool) throws {
        let p = try requireAI()
        guard p.supportsHDR else {
            throw UVCError.unsupported("HDR on \(modelName) (it can freeze AI tracking; set it in OBSBOT Center)")
        }
        try sendAI(p, [0x01, 0x01, on ? 0x01 : 0x00])
    }
}
