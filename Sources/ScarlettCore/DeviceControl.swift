import Foundation

/// The controls the app keeps in step with the interface (see `DeviceSync`).
/// Each holds two bytes.
public enum DeviceControl: Hashable, Sendable {
    /// What feeds a matrix channel.
    case source(channel: Int)
    /// Matrix gain from a channel to a mix bus.
    case gain(channel: Int, bus: Int)
    /// What an output plays, by route number.
    case output(UInt16)
    case outputLevel(UInt16)
    case outputMute(UInt16)
    /// What the Mac records on a USB input (0-based).
    case usbInput(Int)

    public var address: (index: UInt16, value: UInt16) {
        switch self {
        case .source(let channel):        return (0x3200, 0x0600 + UInt16(channel))
        case .gain(let channel, let bus): return (0x3c00, 0x0100 + UInt16(channel << 3) + UInt16(bus & 0x07))
        case .output(let output):         return (0x3300, output)
        // Gain stages are numbered from 1; 0 is the master.
        case .outputLevel(let output):    return (0x0a00, 0x0200 + output + 1)
        case .outputMute(let output):     return (0x0a00, 0x0100 + output + 1)
        case .usbInput(let channel):      return (0x3400, UInt16(channel))
        }
    }

    var isSource: Bool { if case .source = self { true } else { false } }

    /// How loud these bytes make the control, for the controls that set a
    /// level; nil for routing.
    func loudness(_ bytes: [UInt8]) -> Int? {
        switch self {
        case .gain:        return Int(Int8(bitPattern: bytes[1]))
        case .outputLevel: return Int(Int16(bitPattern: UInt16(bytes[0]) | UInt16(bytes[1]) << 8))
        case .outputMute:  return bytes[0] == 0 ? 1 : 0
        case .source, .output, .usbInput: return nil
        }
    }
}

/// The bytes a set of controls should hold.  A control that isn't in it is
/// unknown and left alone.
public typealias DeviceImage = [DeviceControl: [UInt8]]

extension ScarlettDevice {
    public func write(_ control: DeviceControl, _ bytes: [UInt8]) throws {
        let address = control.address
        try controlOut(cmd: 0x01, value: address.value, index: address.index, data: bytes)
    }

    public func read(_ control: DeviceControl) throws -> [UInt8] {
        let address = control.address
        return try controlIn(cmd: 0x01, value: address.value, index: address.index, length: 2)
    }
}

extension MixerSetup {
    /// What the interface should hold for this setup.
    public func image(for profile: DeviceProfile, monoMixPairs: Set<Int> = []) -> DeviceImage {
        var image: DeviceImage = [:]
        for ch in channels.indices {
            image[.source(channel: ch)] = profile.supportedWireByte(for: channels[ch].source).map { [$0, 0] }
            for bus in mixes.indices {
                image[.gain(channel: ch, bus: bus)] =
                    gainBytes(db: gain(channel: ch, bus: bus, monoMixPairs: monoMixPairs))
            }
        }
        for (output, source) in outputs {
            image[.output(output)] = profile.supportedWireByte(for: source).map { [$0, 0] }
        }
        return image
    }
}
