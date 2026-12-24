import Foundation

/// The mixer and routing as read from an interface that reports them.
public struct InterfaceReading {
    public let sources: [SignalSource]
    /// Matrix gains in dB, by channel and bus.
    public let gains: [[Double]]
    /// By route number; empty when the routing replies can't be trusted.
    public let outputs: [UInt16: MixBus]
    /// The bytes themselves, for `DeviceSync.adopt`.
    public let image: DeviceImage
}

extension ScarlettDevice {
    /// Read the mixer, or nil if this unit doesn't report its levels.
    public func readMixer() -> InterfaceReading? {
        var image: DeviceImage = [:]
        func reply(_ control: DeviceControl) -> [UInt8]? {
            let bytes = try? read(control)
            image[control] = bytes
            return bytes
        }

        let outputs = profile.physicalOutputs.map(\.wValue)
        let routing = profile.trustedRouting(replies: outputs.map { reply(.output($0))?.first })

        let channels = 0..<profile.matrixInputCount, buses = 0..<profile.mixBusCount
        let levels = channels.map { ch in buses.map { reply(.gain(channel: ch, bus: $0)) } }
        guard profile.trustsLevels(replies: levels.flatMap { $0 }, routingIsTrusted: routing != nil)
        else { return nil }

        let sources = channels.map { reply(.source(channel: $0))?.first }
        guard !sources.contains(nil) else { return nil }

        if routing == nil { for output in outputs { image[.output(output)] = nil } }
        return InterfaceReading(
            sources: sources.map { profile.signalSource(fromWireByte: $0!) },
            gains: levels.map { $0.map { levelDb($0!) } },
            outputs: routing.map { Dictionary(uniqueKeysWithValues: zip(outputs, $0)) } ?? [:],
            image: image)
    }
}

extension MixerSetup {
    /// A setup that gives exactly what was read.  Pairs that look linked are.
    public init(reading: InterfaceReading, profile: DeviceProfile) {
        self.init(profile: profile)
        outputs = reading.outputs
        for ch in channels.indices {
            for bus in mixes.indices { channels[ch].sends[bus] = Self.send(reading.gains[ch], bus: bus) }
        }
        takeSources(from: reading, profile: profile)
        let linked = LinkInference.linkedPairs(gains: reading.gains, hasSource: reading.sources.map { $0 != .off })
        for left in linked {
            // Mixes the pair is silent in say nothing about its pan.
            for bus in mixes.indices {
                channels[left].sends[bus].pan = -1
                channels[left + 1].sends[bus].pan = 1
            }
            _ = linkIfPlainStereo(left: left)
        }
        clearHiddenSends()
    }

    /// Take over what was changed on the interface behind the app's back.
    /// Where a strip still reads as last sent, its settings stay: a muted
    /// channel is muted, not a fader at −∞.
    /// Returns the mixes that differ.
    public mutating func update(from reading: InterfaceReading, lastSent: DeviceImage,
                                profile: DeviceProfile) -> Set<Int> {
        outputs.merge(reading.outputs) { $1 }
        takeSources(from: reading, profile: profile)

        /// Whether a channel still has the gains last sent for this mix.
        /// Within a dB, as some models may only keep whole ones.
        func isUnchanged(_ channel: Int, _ mix: Int) -> Bool {
            (isStereoMix(mix) ? [mix, mix + 1] : [mix]).allSatisfy {
                let control = DeviceControl.gain(channel: channel, bus: $0)
                guard let read = reading.image[control], let sent = lastSent[control] else { return false }
                return abs(levelDb(read) - levelDb(sent)) < 1
            }
        }
        let changed = mixTabs.flatMap { mix in
            channels.indices.filter { !isUnchanged($0, mix) }.map { (channel: $0, mix: mix) }
        }

        // Solo silences by looking at other strips, so where one of them
        // differs it can't stay: mute what it silenced instead.
        for mix in Set(changed.map(\.mix)) where hasSolo(inMix: mix) {
            for strip in strips {
                if !self[strip, mix].isSoloed { self[strip, mix].isMuted = true }
                self[strip, mix].isSoloed = false
            }
        }
        let linkedBefore = linkedChannels
        for channel in Set(changed.map(\.channel)) { unlink(channel: channel) }
        for (channel, mix) in changed {
            channels[channel].sends[mix] = isStereoMix(mix)
                ? Self.send(reading.gains[channel], bus: mix)
                : Send(level: reading.gains[channel][mix])
        }
        for left in linkedBefore.subtracting(linkedChannels) { _ = linkIfPlainStereo(left: left) }
        return Set(changed.map(\.mix))
    }

    /// Other software can leave a source on two channels, or one this model
    /// doesn't have.  Neither can be saved, so those become Off.
    private mutating func takeSources(from reading: InterfaceReading, profile: DeviceProfile) {
        for ch in channels.indices {
            let source = reading.sources[ch]
            channels[ch].source = profile.supportedWireByte(for: source) == nil ? .off : source
        }
        removeDuplicateSources()
    }

    /// The level and pan behind the two gains of the stereo mix `bus` is in.
    private static func send(_ gains: [Double], bus: Int) -> Send {
        let left = bus - bus % 2
        let send = MixGain.levelAndPan(leftDb: gains[left], rightDb: gains[left + 1])
        return Send(level: send.level, pan: send.pan)
    }
}
