/// Ways to route every output at once.
public enum QuickRouting: CaseIterable, Sendable {
    /// Monitor plays the first mix, the next pair the second…
    case eachMix
    case mainMix
    /// Past the mixer: outputs 3+4 play DAW 3+4.
    case playback
}

extension MixerSetup {
    /// Output pairs that get nothing this way are turned off.
    public mutating func route(_ routing: QuickRouting, profile: DeviceProfile) {
        let playback = profile.sources.filter { $0.category == .daw }.map { profile.mixBus(fromWireByte: $0.byte) }
        for (index, output) in profile.physicalOutputs.enumerated() {
            let pair = index / 2, side = index % 2
            func source(ofMix number: Int) -> MixBus {
                guard mixChoices.indices.contains(number) else { return .off }
                let sides = mixChoices[number].sides
                return (side == 0 ? sides.left : sides.right) ?? .off
            }
            switch routing {
            case .eachMix:  outputs[output.wValue] = source(ofMix: pair)
            case .mainMix:  outputs[output.wValue] = source(ofMix: 0)
            case .playback: outputs[output.wValue] = playback.indices.contains(index) ? playback[index] : .off
            }
        }
    }

    /// The stereo choice a source is part of, for a pair that had its sides
    /// apart.
    public func choice(with source: MixBus?) -> RouteChoice {
        guard let source else { return .off }
        if let bus = source.matrixIndex { return choice(ofMix: bus) }
        return SignalSource.stereoPairs(in: SignalSource.allCases)
            .first { $0.left.bus == source || $0.right.bus == source }.map(RouteChoice.sources) ?? .off
    }

    /// The strip a source comes in on.
    public func strip(with source: MixBus?) -> Int? {
        guard let source, source != .off else { return nil }
        return channels.firstIndex { $0.source.bus == source }.map(strip)
    }
}
