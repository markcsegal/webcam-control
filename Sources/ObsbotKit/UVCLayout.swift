import Foundation

/// The parts of a UVC VideoControl interface we care about, parsed from the
/// device's configuration descriptor. Parsed per device rather than hard-coded,
/// so different OBSBOT models (Meet 2, Meet 4K, ...) work without guessing IDs.
public struct UVCLayout: Sendable {
    public struct Unit: Sendable {
        public let id: UInt8
        /// Bitmap of supported controls, as declared by the device (bit n = spec control n).
        public let controls: [UInt8]

        public func supports(bit: Int) -> Bool {
            let byte = bit / 8
            guard byte < controls.count else { return false }
            return controls[byte] & (1 << (bit % 8)) != 0
        }
    }

    public struct ExtensionUnit: Sendable {
        public let id: UInt8
        public let guid: String
        public let numControls: Int
        public let controls: [UInt8]

        /// Selectors (1-based) the device declares for this XU.
        public var selectors: [UInt8] {
            var out: [UInt8] = []
            for bit in 0..<(controls.count * 8) where controls[bit / 8] & (1 << (bit % 8)) != 0 {
                out.append(UInt8(bit + 1))
            }
            return out
        }
    }

    public var interfaceNumber: UInt8 = 0
    public var cameraTerminal: Unit?
    public var processingUnit: Unit?
    public var extensionUnits: [ExtensionUnit] = []

    public init(configurationDescriptor d: [UInt8]) {
        var i = 0
        var inVideoControl = false
        while i + 2 <= d.count {
            let len = Int(d[i])
            guard len >= 2, i + len <= d.count else { break }
            let desc = Array(d[i..<(i + len)])
            let type = desc[1]

            if type == 0x04, len >= 9 { // INTERFACE
                inVideoControl = desc[5] == 0x0E && desc[6] == 0x01 // CC_VIDEO / SC_VIDEOCONTROL
                if inVideoControl { interfaceNumber = desc[2] }
            } else if type == 0x24, inVideoControl, len >= 3 { // CS_INTERFACE
                switch desc[2] {
                case 0x02 where len >= 15: // VC_INPUT_TERMINAL
                    let terminalType = UInt16(desc[4]) | UInt16(desc[5]) << 8
                    if terminalType == 0x0201 { // ITT_CAMERA
                        let size = Int(desc[14])
                        cameraTerminal = Unit(id: desc[3], controls: Array(desc[15..<min(len, 15 + size)]))
                    }
                case 0x05 where len >= 8: // VC_PROCESSING_UNIT
                    let size = Int(desc[7])
                    processingUnit = Unit(id: desc[3], controls: Array(desc[8..<min(len, 8 + size)]))
                case 0x06 where len >= 24: // VC_EXTENSION_UNIT
                    let pins = Int(desc[21])
                    let sizeAt = 22 + pins
                    guard sizeAt < len else { break }
                    let size = Int(desc[sizeAt])
                    let bm = Array(desc[(sizeAt + 1)..<min(len, sizeAt + 1 + size)])
                    extensionUnits.append(ExtensionUnit(
                        id: desc[3], guid: Self.formatGUID(Array(desc[4..<20])),
                        numControls: Int(desc[20]), controls: bm))
                default:
                    break
                }
            }
            i += len
        }
    }

    /// USB GUIDs store the first three fields little-endian.
    static func formatGUID(_ b: [UInt8]) -> String {
        func hex(_ s: ArraySlice<UInt8>) -> String { s.map { String(format: "%02X", $0) }.joined() }
        let d1 = hex([b[3], b[2], b[1], b[0]][...])
        let d2 = hex([b[5], b[4]][...])
        let d3 = hex([b[7], b[6]][...])
        return "\(d1)-\(d2)-\(d3)-\(hex(b[8..<10]))-\(hex(b[10..<16]))"
    }
}
