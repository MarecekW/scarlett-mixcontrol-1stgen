import Foundation
import ScarlettCore

/// Stands in for a Scarlett on the USB bus: keeps what was written, answers
/// reads from it, and records every write in order.
public final class FakeTransport: ControlTransport, @unchecked Sendable {
    public struct Address: Hashable, Sendable {
        public let index: UInt16
        public let value: UInt16
        public init(index: UInt16, value: UInt16) {
            self.index = index
            self.value = value
        }
    }

    public struct Write: Equatable, Sendable {
        public let cmd: UInt8
        public let address: Address
        public let data: [UInt8]
    }

    /// Any transfer that was tried, whether or not it failed.
    public enum Request: Equatable, Sendable {
        case get(cmd: UInt8, Address, length: UInt16)
        case set(cmd: UInt8, Address, [UInt8])
    }

    /// Which setup reads a unit answers with its real values.  The 8i6 and
    /// 18i8 answer 00 00 to every level and routing read, whatever was set.
    public enum Reads: Sendable { case real, zeroLevelsAndRouting }

    public struct Failure: Error { public init() {} }

    private let lock = NSLock()
    private let reads: Reads
    private var memory: [Address: [UInt8]] = [:]
    private var recorded: [Write] = []
    private var tried: [Request] = []
    private var failing: (@Sendable (Address) -> Bool)?
    private var failedWritesArrive = false
    private var onlyWritesFail = false

    public init(reads: Reads) { self.reads = reads }

    public var writes: [Write] { lock.withLock { recorded } }
    public var requests: [Request] { lock.withLock { tried } }
    public func clearWrites() { lock.withLock { recorded = [] } }

    /// Set what the interface holds, as if it was there before connecting.
    public func preset(index: UInt16, value: UInt16, _ data: [UInt8]) {
        lock.withLock { memory[Address(index: index, value: value)] = data }
    }

    /// What the interface holds now, whether or not it can be read back.
    /// Two zeros if it was never set, as reads answer too.
    public func stored(index: UInt16, value: UInt16) -> [UInt8] {
        lock.withLock { memory[Address(index: index, value: value)] ?? [0, 0] }
    }

    public func preset(_ control: DeviceControl, _ data: [UInt8]) {
        preset(index: control.address.index, value: control.address.value, data)
    }
    public func preset(_ image: DeviceImage) { for (control, bytes) in image { preset(control, bytes) } }
    public func stored(_ control: DeviceControl) -> [UInt8] {
        stored(index: control.address.index, value: control.address.value)
    }

    /// Make transfers to matching addresses fail; nil lets all through again.
    /// With `writesArrive` a write takes effect although it reports an error,
    /// as after a timeout.  With `writesOnly` reads still work.
    public func fail(writesArrive: Bool = false, writesOnly: Bool = false, _ matching: (@Sendable (Address) -> Bool)?) {
        lock.withLock {
            failing = matching
            failedWritesArrive = writesArrive
            onlyWritesFail = writesOnly
        }
    }

    public func controlOut(cmd: UInt8, value: UInt16, index: UInt16, data: [UInt8]) throws {
        try lock.withLock {
            let address = Address(index: index, value: value)
            tried.append(.set(cmd: cmd, address, data))
            let fails = failing?(address) == true
            if fails, !failedWritesArrive { throw Failure() }
            memory[address] = data
            if fails { throw Failure() }
            recorded.append(Write(cmd: cmd, address: address, data: data))
        }
    }

    public func controlIn(cmd: UInt8, value: UInt16, index: UInt16, length: UInt16) throws -> [UInt8] {
        try lock.withLock {
            let address = Address(index: index, value: value)
            tried.append(.get(cmd: cmd, address, length: length))
            if !onlyWritesFail, failing?(address) == true { throw Failure() }
            let zeros = [UInt8](repeating: 0, count: Int(length))
            if cmd == 0x01, reads == .zeroLevelsAndRouting, Self.isLevelOrRoute(address) { return zeros }
            guard let data = memory[address] else { return zeros }
            return Array((data + zeros).prefix(Int(length)))
        }
    }

    public func firmwareBCD() -> UInt16? { 0x0260 }
    public func serialNumber() -> String? { nil }

    /// Mix levels, output routing and USB input routing.
    private static func isLevelOrRoute(_ address: Address) -> Bool {
        switch address.index {
        case 0x3300, 0x3400: return true
        case 0x3c00:         return address.value >= 0x0100
        default:             return false
        }
    }
}
