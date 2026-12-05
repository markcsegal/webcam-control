import Foundation

/// Standard UVC controls (UVC 1.5 spec, Appendix A.9). These need no vendor
/// knowledge: any camera that declares them in its descriptor accepts them.
public enum StandardControl: String, CaseIterable, Sendable {
    // Processing unit
    case brightness, contrast, saturation, sharpness, gain, gamma, hue
    case backlight = "backlight-compensation"
    case powerLine = "power-line-frequency"
    case whiteBalanceAuto = "wb-auto"
    case whiteBalance = "wb-temperature"
    // Camera terminal
    case exposureMode = "exposure-mode"
    case exposureTime = "exposure-time"
    case focusAuto = "focus-auto"
    case focus
    case zoom

    public enum Entity: Sendable { case cameraTerminal, processingUnit }

    public var entity: Entity {
        switch self {
        case .exposureMode, .exposureTime, .focusAuto, .focus, .zoom: return .cameraTerminal
        default: return .processingUnit
        }
    }

    /// Control selector.
    public var selector: UInt8 {
        switch self {
        case .backlight: return 0x01
        case .brightness: return 0x02
        case .contrast: return 0x03
        case .gain: return 0x04
        case .powerLine: return 0x05
        case .hue: return 0x06
        case .saturation: return 0x07
        case .sharpness: return 0x08
        case .gamma: return 0x09
        case .whiteBalance: return 0x0A
        case .whiteBalanceAuto: return 0x0B
        case .exposureMode: return 0x02
        case .exposureTime: return 0x04
        case .focus: return 0x06
        case .focusAuto: return 0x08
        case .zoom: return 0x0B
        }
    }

    /// Bit in the unit's bmControls that declares support.
    public var bit: Int {
        switch self {
        case .brightness: return 0
        case .contrast: return 1
        case .hue: return 2
        case .saturation: return 3
        case .sharpness: return 4
        case .gamma: return 5
        case .whiteBalance: return 6
        case .backlight: return 8
        case .gain: return 9
        case .powerLine: return 10
        case .whiteBalanceAuto: return 12
        case .exposureMode: return 1
        case .exposureTime: return 3
        case .focus: return 5
        case .zoom: return 9
        case .focusAuto: return 17
        }
    }

    public var length: Int {
        switch self {
        case .exposureTime: return 4
        case .whiteBalanceAuto, .exposureMode, .focusAuto, .powerLine: return 1
        default: return 2
        }
    }

    /// Spec-defined signed controls.
    public var isSigned: Bool { self == .brightness || self == .hue }

    public var summary: String {
        switch self {
        case .whiteBalance: return "white balance temperature, Kelvin (needs wb-auto 0)"
        case .whiteBalanceAuto: return "auto white balance, 1=on 0=off"
        case .exposureMode: return "1=manual 2=auto 4=shutter-priority 8=aperture-priority"
        case .exposureTime: return "exposure time, units of 100µs (needs manual exposure)"
        case .powerLine: return "anti-flicker: 0=off 1=50Hz 2=60Hz 3=auto"
        case .backlight: return "backlight compensation"
        case .focusAuto: return "autofocus, 1=on 0=off"
        default: return rawValue
        }
    }
}

public struct ControlValue: Sendable {
    public let current: Int
    public let min: Int?
    public let max: Int?
    public let defaultValue: Int?
}

extension UVCDevice {
    func unitID(for c: StandardControl) throws -> UInt8 {
        let unit: UVCLayout.Unit?
        switch c.entity {
        case .cameraTerminal: unit = layout.cameraTerminal
        case .processingUnit: unit = layout.processingUnit
        }
        guard let u = unit, u.supports(bit: c.bit) else { throw UVCError.unsupported(c.rawValue) }
        return u.id
    }

    public func supports(_ c: StandardControl) -> Bool { (try? unitID(for: c)) != nil }

    private func decode(_ b: [UInt8], _ c: StandardControl) -> Int {
        var v = 0
        for (i, byte) in b.prefix(c.length).enumerated() { v |= Int(byte) << (8 * i) }
        if c.isSigned, c.length < 8, v & (1 << (8 * c.length - 1)) != 0 { v -= 1 << (8 * c.length) }
        return v
    }

    public func read(_ c: StandardControl) throws -> ControlValue {
        let unit = try unitID(for: c)
        func q(_ r: UVCRequest) -> Int? {
            (try? get(r, unit: unit, selector: c.selector, length: c.length)).map { decode($0, c) }
        }
        let cur = try decode(get(.getCur, unit: unit, selector: c.selector, length: c.length), c)
        // Bitmap/enum controls have no meaningful MIN/MAX.
        let ranged = c.length > 1 || c == .powerLine ? true : false
        return ControlValue(current: cur, min: ranged ? q(.getMin) : nil, max: ranged ? q(.getMax) : nil,
                            defaultValue: q(.getDef))
    }

    public func write(_ c: StandardControl, _ value: Int) throws {
        let unit = try unitID(for: c)
        if c.length > 1 || c == .powerLine {
            let info = try read(c)
            if let lo = info.min, let hi = info.max, !(lo...hi).contains(value) {
                throw UVCError.invalidValue("\(c.rawValue) must be in \(lo)...\(hi)")
            }
        }
        var bytes: [UInt8] = []
        for i in 0..<c.length { bytes.append(UInt8(truncatingIfNeeded: value >> (8 * i))) }
        try set(unit: unit, selector: c.selector, data: bytes)
    }
}
