import Foundation

extension DeviceProfile {
    /// Focusrite's own default mixer sources, by matrix channel.
    public var standardMixerSources: [SignalSource] {
        let analog: [SignalSource] = [.analog1, .analog2, .analog3, .analog4,
                                      .analog5, .analog6, .analog7, .analog8]
        let daw: [SignalSource] = [.daw1, .daw2]
        switch productID {
        case 0x8014, 0x800c:   // 18i8, 18i20
            return analog + Array(repeating: .off, count: 8) + daw
        case 0x8004:           // 18i6
            return analog + [.adat1, .adat2, .adat3, .adat4, .adat5, .adat6, .spdif1, .spdif2] + daw
        default:               // 8i6, 6i6
            return Array(analog[..<4]) + [.spdif1, .spdif2]
                + Array(repeating: .off, count: 8) + daw + [.off, .off]
        }
    }

    /// Whether Monitor and Phones start on the first mix.  The compact models
    /// start on DAW 1/2 instead, so the Mac plays straight away.
    var standardOutputsPlayMix: Bool { sources.contains { $0.displayName.hasPrefix("ADAT") } }

    /// Labels of the pairs people listen on: Monitor and every Phones pair.
    public var listeningPairLabels: Set<String> {
        Set(physicalOutputs.map(\.pairLabel).filter { $0 == "Monitor" || $0.hasPrefix("Phones") })
    }
}

extension MixerSetup {
    /// The setup "Standard setup" loads: every mix has every channel at 0 dB,
    /// DAW 1/2 linked, and Monitor and Phones playing.
    public static func standard(for profile: DeviceProfile) -> MixerSetup {
        var setup = MixerSetup(profile: profile)
        for (channel, source) in profile.standardMixerSources.enumerated() {
            setup.channels[channel].source = source
        }
        if let daw = setup.channels.firstIndex(where: { $0.source == .daw1 }) { setup.link(channel: daw) }
        let sides: (left: MixBus, right: MixBus) = profile.standardOutputsPlayMix ? (.m1, .m2) : (.daw1, .daw2)
        for output in profile.physicalOutputs {
            let isPlaying = profile.listeningPairLabels.contains(output.pairLabel)
            setup.outputs[output.wValue] = isPlaying ? (output.isLeft ? sides.left : sides.right) : .off
        }
        return setup
    }
}
