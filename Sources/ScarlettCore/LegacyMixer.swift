import Foundation

/// The mixer as versions up to 0.3.0-beta.1 saved it: a level and a pan per
/// channel and mix pair, one mute and one solo per channel.
public struct LegacyMixer {
    public var levels: [[Double]]
    public var pans: [[Double]]
    public var mutes: [Bool]
    public var solos: [Bool]
    /// `SignalSource` raw values.
    public var sources: [UInt8]
    public var names: [String]
    public var linkedLefts: [Int]
    /// Route number to `MixBus` raw value.
    public var routes: [UInt16: UInt8]

    public init(levels: [[Double]], pans: [[Double]], mutes: [Bool], solos: [Bool], sources: [UInt8],
                names: [String], linkedLefts: [Int], routes: [UInt16: UInt8]) {
        self.levels = levels
        self.pans = pans
        self.mutes = mutes
        self.solos = solos
        self.sources = sources
        self.names = names
        self.linkedLefts = linkedLefts
        self.routes = routes
    }

    /// The same setup in today's form, with the same gains, or nil if it
    /// doesn't fit the model.  `unlinked` are the pairs that sounded in a way
    /// one stereo strip can't: they become two channels.
    public func converted(for profile: DeviceProfile) -> (setup: MixerSetup, unlinked: [Int])? {
        let count = profile.matrixInputCount, pairs = profile.stereoPairCount
        guard levels.count == count, levels.allSatisfy({ $0.count == pairs }),
              pans.count == count, pans.allSatisfy({ $0.count == pairs }),
              mutes.count == count, solos.count == count,
              sources.count == count, names.count == count else { return nil }

        var old = self
        if profile.isCompact { old.claimDawReturn() }

        var setup = MixerSetup(profile: profile)
        for ch in 0..<count {
            let source = SignalSource(rawValue: old.sources[ch]) ?? .off
            setup.channels[ch].source = profile.supportedWireByte(for: source) == nil ? .off : source
            setup.channels[ch].name = old.names[ch]
            for bus in setup.mixes.indices {
                setup.channels[ch].sends[bus] = .init(level: min(max(old.levels[ch][bus / 2], MixGain.floorDb), MixGain.maxDb),
                                                      pan: min(max(old.pans[ch][bus / 2], -1), 1),
                                                      isMuted: old.mutes[ch], isSoloed: old.solos[ch])
            }
        }
        setup.removeDuplicateSources()
        setup.clearHiddenSends()

        var unlinked: [Int] = []
        for left in Set(old.linkedLefts).sorted() where left.isMultiple(of: 2) && (0..<count - 1).contains(left) {
            if !setup.linkIfPlainStereo(left: left) { unlinked.append(left) }
        }

        for (output, raw) in routes {
            guard profile.physicalOutputs.contains(where: { $0.wValue == output }),
                  let source = MixBus(rawValue: raw), profile.supportedWireByte(for: source) != nil
            else { continue }
            setup.outputs[output] = source
        }
        return (setup, unlinked)
    }

    /// The old app did this on every connect and preset load on the 8i6 and
    /// 6i6: DAW 1/2 on channels 15/16, hard left and right, linked.
    private mutating func claimDawReturn() {
        for (channel, source, pan) in [(14, SignalSource.daw1, -1.0), (15, .daw2, 1.0)] {
            for ch in sources.indices where sources[ch] == source.rawValue { sources[ch] = SignalSource.off.rawValue }
            sources[channel] = source.rawValue
            pans[channel] = pans[channel].map { _ in pan }
        }
        if !linkedLefts.contains(14) { linkedLefts.append(14) }
    }
}
