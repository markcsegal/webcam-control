import Foundation

/// Standard UVC CT_PANTILT_ABSOLUTE (selector 0x0D): two little-endian Int32,
/// pan then tilt, in arc-seconds. Exposed here in degrees. On OBSBOT cameras this
/// moves the frame only while AI tracking is off; it is most useful zoomed in.
public struct PanTilt: Sendable, Equatable {
    public var pan: Double
    public var tilt: Double
    public init(pan: Double, tilt: Double) { self.pan = pan; self.tilt = tilt }
}

public struct PanTiltRange: Sendable {
    public let min: PanTilt
    public let max: PanTilt
    public let step: Double
}

extension UVCDevice {
    private static let panTiltSelector: UInt8 = 0x0D
    private static let panTiltBit = 11

    private func panTiltUnit() throws -> UInt8 {
        guard let ct = layout.cameraTerminal, ct.supports(bit: Self.panTiltBit) else {
            throw UVCError.unsupported("pan/tilt")
        }
        return ct.id
    }

    public var supportsPanTilt: Bool { (try? panTiltUnit()) != nil }

    private func decodePT(_ b: [UInt8]) -> PanTilt {
        func i32(_ o: Int) -> Int32 {
            guard b.count >= o + 4 else { return 0 }
            return Int32(bitPattern: UInt32(b[o]) | UInt32(b[o + 1]) << 8 | UInt32(b[o + 2]) << 16 | UInt32(b[o + 3]) << 24)
        }
        return PanTilt(pan: Double(i32(0)) / 3600, tilt: Double(i32(4)) / 3600)
    }

    public func panTiltRange() throws -> PanTiltRange {
        let u = try panTiltUnit()
        let lo = decodePT(try get(.getMin, unit: u, selector: Self.panTiltSelector, length: 8))
        let hi = decodePT(try get(.getMax, unit: u, selector: Self.panTiltSelector, length: 8))
        let res = decodePT(try get(.getRes, unit: u, selector: Self.panTiltSelector, length: 8))
        return PanTiltRange(min: lo, max: hi, step: Swift.max(res.pan, 1.0 / 3600))
    }

    public func readPanTilt() throws -> PanTilt {
        decodePT(try get(.getCur, unit: panTiltUnit(), selector: Self.panTiltSelector, length: 8))
    }

    /// Values are clamped to the device range.
    ///
    /// Tiny 3 firmware quirk (docs/PROTOCOL.md): a write whose pan equals the
    /// previous write's pan moves pan somewhere wrong. So the pan sent carries a
    /// tiny offset (a few arc-seconds, far below the 1° resolution) that never
    /// repeats the last value. The per-process salt makes a repeat across
    /// processes (CLI, menu app, Stream Deck) unlikely too.
    private static let panSalt = Int32.random(in: 1...29)

    public func setPanTilt(_ pt: PanTilt) throws {
        let u = try panTiltUnit()
        let r = try panTiltRange()
        func arcsec(_ deg: Double, _ lo: Double, _ hi: Double) -> Int32 {
            Int32((Swift.min(Swift.max(deg, lo), hi) * 3600).rounded())
        }
        func bytes(_ v: Int32) -> [UInt8] {
            let bits = UInt32(bitPattern: v)
            return [UInt8(bits & 0xff), UInt8(bits >> 8 & 0xff), UInt8(bits >> 16 & 0xff), UInt8(bits >> 24)]
        }
        let base = arcsec(pt.pan, r.min.pan, r.max.pan)
        let lo = arcsec(r.min.pan, r.min.pan, r.max.pan), hi = arcsec(r.max.pan, r.min.pan, r.max.pan)
        let salt = Self.panSalt
        let pan = [base + salt, base - salt, base + salt + 1, base - salt - 1]
            .first { (lo...hi).contains($0) && $0 != lastPanArcsec } ?? base
        try set(unit: u, selector: Self.panTiltSelector,
                data: bytes(pan) + bytes(arcsec(pt.tilt, r.min.tilt, r.max.tilt)))
        lastPanArcsec = pan
    }
}
