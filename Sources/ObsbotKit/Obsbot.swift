import Foundation

/// OBSBOT (Remo Tech) cameras. Current vendor ID 0x3564; older models
/// (original Meet 4K, per samliddicott/meet4k) reportedly use 0x6E30.
public enum Obsbot {
    public static let vendorIDs: [UInt16] = [0x3564, 0x6E30]

    /// Known product IDs. Others with the vendor ID still work for standard controls.
    public static let models: [UInt16: String] = [
        0xFEFB: "Meet 2",
        0xFEFE: "Meet SE",
        0xFEFC: "Tail 2",
        0xFF02: "Tiny 3",
        0xFEF3: "Meet 4K", // reported (6e30:fef3), unverified
    ]

    /// Models whose vendor (AI) command set has been verified on real hardware,
    /// and which command dialect each speaks. Other models get standard UVC
    /// controls only, so we never send untested vendor writes to a camera.
    /// See docs/PROTOCOL.md before adding one.
    public static let aiVerifiedProducts: [UInt16: AIProtocol] = [
        0xFEFB: .meet, 0xFEFE: .meet, 0xFF02: .tiny,
    ]

    /// Models whose pan/tilt readback reports pan with the opposite sign to what
    /// was written (verified: Meet 2, Meet SE). The Tiny 3 reads back as written.
    public static let panReadbackInvertedProducts: Set<UInt16> = [0xFEFB, 0xFEFE]

    /// Names for a list of cameras, adding a serial suffix when two share a model name.
    public static func displayNames(_ cams: [UVCDevice]) -> [String] {
        let names = cams.map(\.modelName)
        return zip(cams, names).map { cam, name in
            guard names.filter({ $0 == name }).count > 1 else { return name }
            let tag = cam.info.serial.isEmpty ? String(format: "port %X", cam.info.locationID) : "…" + cam.info.serial.suffix(4)
            return "\(name) · \(tag)"
        }
    }

    /// All connected OBSBOT cameras that expose a UVC VideoControl interface.
    public static func cameras() -> [UVCDevice] {
        vendorIDs.flatMap { UVCDevice.list(vendorID: $0) }.compactMap { info in
            guard let dev = try? UVCDevice(info), dev.layout.cameraTerminal != nil || dev.layout.processingUnit != nil
            else { return nil }
            return dev
        }
    }

    /// Select a camera by 1-based index or case-insensitive name/serial substring. nil = first.
    public static func camera(matching query: String?) throws -> UVCDevice {
        let all = cameras()
        guard !all.isEmpty else { throw UVCError.notFound("no OBSBOT cameras connected") }
        guard let q = query else { return all[0] }
        if let n = Int(q), n >= 1, n <= all.count { return all[n - 1] }
        if let hit = all.first(where: { $0.info.product.localizedCaseInsensitiveContains(q) || $0.info.serial == q }) {
            return hit
        }
        throw UVCError.notFound(q)
    }
}

extension UVCDevice {
    /// Human model name: from the known table, else the USB product string.
    public var modelName: String {
        Obsbot.models[info.productID].map { "OBSBOT \($0)" } ?? info.product
    }

    /// The verified AI command dialect, or nil for standard controls only.
    public var aiProtocol: AIProtocol? {
        guard info.vendorID == 0x3564, vendorUnit != nil else { return nil }
        return Obsbot.aiVerifiedProducts[info.productID]
    }

    /// True only for models whose AI command set is verified (see Obsbot.aiVerifiedProducts).
    public var supportsAI: Bool { aiProtocol != nil }

    /// True if pan reads back with inverted sign (see Obsbot.panReadbackInvertedProducts).
    public var panReadbackInverted: Bool { Obsbot.panReadbackInvertedProducts.contains(info.productID) }

    /// Stable identity for remembering a camera across launches and USB ports.
    public var persistentID: String {
        info.serial.isEmpty
            ? String(format: "%04x:%04x@%08x", info.vendorID, info.productID, info.locationID)
            : String(format: "%04x:%04x:", info.vendorID, info.productID) + info.serial
    }

    /// The vendor extension unit (OBSBOT cameras expose one).
    public var vendorUnit: UVCLayout.ExtensionUnit? { layout.extensionUnits.first }

    /// Read-only: current value of a vendor XU selector, using the device-reported length.
    public func readVendor(selector: UInt8, unit: UInt8? = nil) throws -> [UInt8] {
        guard let u = unit ?? vendorUnit?.id else { throw UVCError.unsupported("vendor extension unit") }
        let lenBytes = try get(.getLen, unit: u, selector: selector, length: 2)
        let len = Int(lenBytes[0]) | Int(lenBytes.count > 1 ? lenBytes[1] : 0) << 8
        return try get(.getCur, unit: u, selector: selector, length: len)
    }

    /// Write to a vendor XU selector; payload is zero-padded to the device-reported length.
    public func writeVendor(selector: UInt8, payload: [UInt8], unit: UInt8? = nil) throws {
        guard let u = unit ?? vendorUnit?.id else { throw UVCError.unsupported("vendor extension unit") }
        let lenBytes = try get(.getLen, unit: u, selector: selector, length: 2)
        let len = Int(lenBytes[0]) | Int(lenBytes.count > 1 ? lenBytes[1] : 0) << 8
        guard payload.count <= len else { throw UVCError.invalidValue("payload longer than \(len) bytes") }
        try set(unit: u, selector: selector, data: payload + [UInt8](repeating: 0, count: len - payload.count))
    }
}
