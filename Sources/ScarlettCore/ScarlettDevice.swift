import Foundation

// MARK: - Errors

public enum ScarlettError: Error, CustomStringConvertible {
    case deviceNotFound(vid: UInt16, pid: UInt16)
    /// A recognised 1st-gen Scarlett with no software mixer (e.g. 2i4).
    case noSoftwareMixer(modelName: String, pid: UInt16)
    case ioReturn(String, IOReturn)
    case queryInterface(HRESULT)
    case invalidArgument(String)
    /// This build may only read from the interface.
    case writesBlocked
    /// Something the user set couldn't be sent.
    case changesNotSent

    public var description: String {
        switch self {
        case .deviceNotFound(let v, let p):
            return String(format: "Scarlett not found (VID 0x%04x / PID 0x%04x).", v, p)
        case .noSoftwareMixer(let name, let p):
            return String(format: "%@ (1st Gen, PID 0x%04x) has no software mixer — it is controlled from its front panel.", name, p)
        case .ioReturn(let op, let r):
            return String(format: "%@ failed: 0x%08x (%d)", op, UInt32(bitPattern: r), r)
        case .queryInterface(let h):
            return String(format: "QueryInterface failed: 0x%08x", UInt32(bitPattern: Int32(h)))
        case .invalidArgument(let m):
            return "invalid argument: \(m)"
        case .writesBlocked:
            return "writing to the interface is turned off in this build"
        case .changesNotSent:
            return "some changes couldn't be sent to the interface"
        }
    }
}

// MARK: - Transport

/// The two control transfers the Scarlett protocol uses, plus what the USB
/// descriptor says.  A protocol so tests can stand in for the hardware.
public protocol ControlTransport: AnyObject {
    /// Class request, OUT (host to device).
    func controlOut(cmd: UInt8, value: UInt16, index: UInt16, data: [UInt8]) throws
    /// Class request, IN (device to host).
    func controlIn(cmd: UInt8, value: UInt16, index: UInt16, length: UInt16) throws -> [UInt8]
    func firmwareBCD() -> UInt16?
    func serialNumber() -> String?
}

// MARK: - ScarlettDevice

/// A connected 1st-gen Scarlett.  The controls themselves are in
/// `ScarlettProtocol.swift`; every one of them goes through `controlOut` and
/// `controlIn` here.
public final class ScarlettDevice {
    /// The connected model.  Drives every model-specific decision in the UI
    /// and protocol layer (byte values, matrix dimensions, switches).
    public let profile: DeviceProfile
    /// False: nothing is ever written to the interface.
    public let writesAllowed: Bool

    private let transport: ControlTransport

    public init(profile: DeviceProfile, transport: ControlTransport, writesAllowed: Bool) {
        self.profile = profile
        self.transport = transport
        self.writesAllowed = writesAllowed
    }

    /// Open the first 1st-gen Scarlett found on the bus.
    public convenience init(preferring productID: UInt16? = nil, writesAllowed: Bool) throws {
        let usb = try USBControlTransport(preferring: productID)
        self.init(profile: usb.profile, transport: usb, writesAllowed: writesAllowed)
    }

    /// Throws `ScarlettError.writesBlocked`, without touching the interface,
    /// when `writesAllowed` is false.
    public func controlOut(cmd: UInt8, value: UInt16, index: UInt16, data: [UInt8]) throws {
        guard writesAllowed else { throw ScarlettError.writesBlocked }
        try transport.controlOut(cmd: cmd, value: value, index: index, data: data)
    }

    public func controlIn(cmd: UInt8, value: UInt16, index: UInt16, length: UInt16) throws -> [UInt8] {
        try transport.controlIn(cmd: cmd, value: value, index: index, length: length)
    }

    public func firmwareBCD() -> UInt16? { transport.firmwareBCD() }
    public func serialNumber() -> String? { transport.serialNumber() }
}
