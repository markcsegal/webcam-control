import CUVC
import Foundation

public enum UVCError: Error, CustomStringConvertible {
    case notFound(String)
    case openFailed
    case transfer(request: String, code: Int32)
    case unsupported(String)
    case invalidValue(String)

    public var description: String {
        switch self {
        case .notFound(let what): return "camera not found: \(what)"
        case .openFailed: return "could not open USB device"
        case .transfer(let req, let code): return "\(req) failed (IOReturn 0x\(String(code, radix: 16)))"
        case .unsupported(let what): return "not supported by this camera: \(what)"
        case .invalidValue(let msg): return msg
        }
    }
}

/// UVC class-specific request codes (UVC 1.5 §A.8).
public enum UVCRequest: UInt8, Sendable {
    case setCur = 0x01
    case getCur = 0x81, getMin = 0x82, getMax = 0x83, getRes = 0x84
    case getLen = 0x85, getInfo = 0x86, getDef = 0x87
}

public struct USBDeviceInfo: Sendable, Hashable {
    public let locationID: UInt32
    public let vendorID: UInt16
    public let productID: UInt16
    public let product: String
    public let serial: String
}

/// A UVC device opened for control requests only. The system camera driver keeps
/// ownership of video streaming; this never claims or detaches anything.
public final class UVCDevice {
    public let info: USBDeviceInfo
    public let layout: UVCLayout
    private let handle: OpaquePointer
    /// Raw pan (arc-seconds) of the last CT_PANTILT_ABSOLUTE write; see `setPanTilt`.
    var lastPanArcsec: Int32?

    public static func list(vendorID: UInt16 = 0) -> [USBDeviceInfo] {
        var buf = [cuvc_device_info](repeating: cuvc_device_info(), count: 32)
        let n = Int(cuvc_list(vendorID, &buf, Int32(buf.count)))
        return buf.prefix(n).map { d in
            var d = d
            let product = withUnsafeBytes(of: &d.product) { String(cString: $0.bindMemory(to: CChar.self).baseAddress!) }
            let serial = withUnsafeBytes(of: &d.serial) { String(cString: $0.bindMemory(to: CChar.self).baseAddress!) }
            return USBDeviceInfo(locationID: d.location_id, vendorID: d.vendor_id, productID: d.product_id,
                                 product: product, serial: serial)
        }
    }

    public init(_ info: USBDeviceInfo) throws {
        guard let h = cuvc_open(info.locationID) else { throw UVCError.openFailed }
        handle = h
        self.info = info
        var buf = [UInt8](repeating: 0, count: 8192)
        let n = cuvc_config_descriptor(h, &buf, Int32(buf.count))
        guard n > 0 else { cuvc_close(h); throw UVCError.openFailed }
        layout = UVCLayout(configurationDescriptor: Array(buf.prefix(Int(n))))
    }

    deinit { cuvc_close(handle) }

    /// Class-specific request to a unit/terminal on the VideoControl interface.
    /// wValue = selector << 8, wIndex = unit << 8 | interface (UVC 1.5 §4.2.1).
    public func request(_ req: UVCRequest, unit: UInt8, selector: UInt8, length: Int,
                        data: [UInt8]? = nil) throws -> [UInt8] {
        var buf = data ?? [UInt8](repeating: 0, count: length)
        if buf.count < length { buf += [UInt8](repeating: 0, count: length - buf.count) }
        let isSet = req == .setCur
        let n = cuvc_control(handle, isSet ? 0x21 : 0xA1, req.rawValue,
                             UInt16(selector) << 8, UInt16(unit) << 8 | UInt16(layout.interfaceNumber),
                             &buf, UInt16(length))
        guard n >= 0 else {
            throw UVCError.transfer(request: "\(req) unit \(unit) sel \(selector)", code: -n)
        }
        return Array(buf.prefix(Int(n)))
    }

    public func get(_ req: UVCRequest = .getCur, unit: UInt8, selector: UInt8, length: Int) throws -> [UInt8] {
        try request(req, unit: unit, selector: selector, length: length)
    }

    public func set(unit: UInt8, selector: UInt8, data: [UInt8]) throws {
        _ = try request(.setCur, unit: unit, selector: selector, length: data.count, data: data)
    }
}
