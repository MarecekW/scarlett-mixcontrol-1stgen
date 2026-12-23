import Foundation

/// What feeds a stereo pair of outputs, or of USB inputs, as one choice.
public enum RouteChoice: Hashable, Sendable {
    case off
    /// A stereo mix, by pair (0 = M1+M2).
    case stereoMix(Int)
    /// One mono mix on both sides, by bus.
    case monoMix(Int)
    /// Two sources that belong together: "Analog 1+2".
    case sources(StereoSourcePair)
    /// Any other two; nil is not set.
    case split(left: MixBus?, right: MixBus?)

    public var sides: (left: MixBus?, right: MixBus?) {
        switch self {
        case .off:                         return (.off, .off)
        case .stereoMix(let pair):         return (.fromMatrixIndex(pair * 2), .fromMatrixIndex(pair * 2 + 1))
        case .monoMix(let bus):            return (.fromMatrixIndex(bus), .fromMatrixIndex(bus))
        case .sources(let pair):           return (pair.left.bus, pair.right.bus)
        case .split(let left, let right):  return (left, right)
        }
    }
}

extension RouteChoice {
    /// A mix it plays on either side, by bus.
    public var mix: Int? { sides.left?.matrixIndex ?? sides.right?.matrixIndex }
}

extension SignalSource {
    /// The same signal as something an output or meter can name.
    public var bus: MixBus { MixBus(rawValue: rawValue) ?? .off }
}

extension MixerSetup {
    public func routeChoice(left: MixBus?, right: MixBus?) -> RouteChoice {
        guard let left, let right else { return .split(left: left, right: right) }
        if left == .off, right == .off { return .off }
        if let l = left.matrixIndex, let r = right.matrixIndex {
            if l.isMultiple(of: 2), r == l + 1, isStereoMix(l) { return .stereoMix(l / 2) }
            if l == r, !isStereoMix(l) { return .monoMix(l) }
        }
        if let source = SignalSource(rawValue: left.rawValue), let partner = source.stereoRightPartner,
           partner.bus == right {
            return .sources(StereoSourcePair(left: source, right: partner))
        }
        return .split(left: left, right: right)
    }

    /// The mixes a pair can play: a stereo one once, split ones separately.
    public var mixChoices: [RouteChoice] { mixTabs.map(choice(ofMix:)) }

    public func choice(ofMix bus: Int) -> RouteChoice { isStereoMix(bus) ? .stereoMix(bus / 2) : .monoMix(bus) }

    // MARK: - Titles

    /// The name given to a mix, or "Mix 1+2", or "Mix 3" for a mono one.
    public func title(ofMix bus: Int) -> String {
        let bus = mix(of: bus)
        if !mixes[bus].name.isEmpty { return mixes[bus].name }
        return isStereoMix(bus) ? "Mix \(Self.pairNumber(of: bus))" : "Mix \(bus + 1)"
    }

    public func title(of choice: RouteChoice) -> String {
        switch choice {
        case .off:                        return "Off"
        case .stereoMix(let pair):        return title(ofMix: pair * 2)
        case .monoMix(let bus):           return title(ofMix: bus)
        case .sources(let pair):          return pair.name
        case .split(nil, nil):            return "Not set"
        case .split(let left, let right): return "\(title(ofSide: left)) / \(title(ofSide: right))"
        }
    }

    /// "Main L" for one side of a stereo mix.
    public func title(ofSide source: MixBus?) -> String {
        guard let source else { return "Not set" }
        guard let bus = source.matrixIndex else { return source.displayName }
        return isStereoMix(bus) ? "\(title(ofMix: bus)) \(bus.isMultiple(of: 2) ? "L" : "R")" : title(ofMix: bus)
    }
}
