import Foundation

/// Everything a user sets up in the mixer: the saved state, presets, snapshot
/// files and undo all use this one type.  Output levels, USB inputs and
/// hardware switches aren't part of it.
///
/// Mixes are the device's single buses (M1, M2, …).  Two neighbours form a
/// stereo mix unless the pair is in `splitMixPairs`; a stereo mix is stored in
/// its left bus.  In the same way a linked channel pair is stored in its left
/// channel.  The other half's settings are always `Send()`, so setups that
/// look the same are equal.
public struct MixerSetup: Codable, Equatable, Sendable {
    public struct Send: Codable, Equatable, Sendable {
        /// Fader, `MixGain.floorDb` (off) … `MixGain.maxDb`.
        public var level: Double = 0
        /// -1 … +1; the balance of a linked pair.
        public var pan: Double = 0
        /// 1 = full stereo, 0 = mono.  Linked pairs only.
        public var width: Double = 1
        public var isMuted = false
        public var isSoloed = false

        public init(level: Double = 0, pan: Double = 0, width: Double = 1,
                    isMuted: Bool = false, isSoloed: Bool = false) {
            self.level = level
            self.pan = pan
            self.width = width
            self.isMuted = isMuted
            self.isSoloed = isSoloed
        }
    }

    public struct Channel: Codable, Equatable, Sendable {
        /// Change it with `setStripSource`, so no two channels have the same one.
        public internal(set) var source: SignalSource = .off
        /// Empty: show the source's name.
        public var name = ""
        /// Palette index; nil = no colour chosen.
        public var color: Int?
        /// One per mix bus.
        public var sends: [Send]
    }

    public struct Mix: Codable, Equatable, Sendable {
        /// Empty: show the default name.
        public var name = ""
        public var color: Int?

        public init(name: String = "", color: Int? = nil) {
            self.name = name
            self.color = color
        }
    }

    public let productID: UInt16
    public var channels: [Channel]
    public var mixes: [Mix]
    /// Left channels (0, 2, …) of linked pairs.
    public private(set) var linkedChannels: Set<Int> = []
    /// Mix pairs (0 = M1+M2, …) used as two mono mixes.
    public private(set) var splitMixPairs: Set<Int> = []
    /// What each output plays, by route number.  A missing output is unknown:
    /// it's shown as not set and never sent.
    public var outputs: [UInt16: MixBus] = [:]

    /// All channels off, every fader at 0 dB, every output not set.
    public init(profile: DeviceProfile) {
        productID = profile.productID
        mixes = Array(repeating: Mix(), count: profile.mixBusCount)
        channels = Array(
            repeating: Channel(sends: Array(repeating: Send(), count: profile.mixBusCount)),
            count: profile.matrixInputCount
        )
    }

    /// Whether this fits the model and has only values the app can make.
    /// Check anything that was read from disk.
    public func isValid(for profile: DeviceProfile) -> Bool {
        productID == profile.productID
            && channels.count == profile.matrixInputCount
            && mixes.count == profile.mixBusCount
            && channels.allSatisfy { $0.sends.count == profile.mixBusCount
                && profile.supportedWireByte(for: $0.source) != nil
                && $0.sends.allSatisfy { (MixGain.floorDb...MixGain.maxDb).contains($0.level)
                    && (-1...1).contains($0.pan) && (0...1).contains($0.width) } }
            && Set(playedSources).count == playedSources.count
            && linkedChannels.allSatisfy { $0.isMultiple(of: 2) && channels.indices.contains($0 + 1) }
            && splitMixPairs.allSatisfy { (0..<profile.stereoPairCount).contains($0) }
            && outputs.allSatisfy { output, source in
                profile.physicalOutputs.contains { $0.wValue == output }
                    && profile.supportedWireByte(for: source) != nil
            }
    }

    private var playedSources: [SignalSource] { channels.map(\.source).filter { $0 != .off } }

    // MARK: - Pairs

    public func isLinked(_ channel: Int) -> Bool { linkedChannels.contains(Self.leftOfPair(channel)) }
    public func isStereoMix(_ bus: Int) -> Bool { !splitMixPairs.contains(bus / 2) }

    /// The channel that holds this channel's settings.
    public func strip(of channel: Int) -> Int { isLinked(channel) ? Self.leftOfPair(channel) : channel }
    /// One channel, or both of a linked pair.
    public func channels(ofStrip channel: Int) -> [Int] {
        isLinked(channel) ? [strip(of: channel), strip(of: channel) + 1] : [channel]
    }
    /// The bus that holds this bus's settings.
    public func mix(of bus: Int) -> Int { isStereoMix(bus) ? Self.leftOfPair(bus) : bus }

    /// Channels with a strip of their own (a linked pair has one).
    public var strips: [Int] { channels.indices.filter { strip(of: $0) == $0 } }
    /// Buses with a tab of their own (a stereo mix has one).
    public var mixTabs: [Int] { mixes.indices.filter { mix(of: $0) == $0 } }

    private static func leftOfPair(_ index: Int) -> Int { index - index % 2 }

    /// The settings of a strip in a mix, whichever side of a pair is asked for.
    public subscript(channel: Int, bus: Int) -> Send {
        get { channels[strip(of: channel)].sends[mix(of: bus)] }
        set { channels[strip(of: channel)].sends[mix(of: bus)] = newValue }
    }

    // MARK: - Gains

    public func hasSolo(inMix bus: Int) -> Bool {
        strips.contains { self[$0, bus].isSoloed }
    }

    /// Not muted, nor silenced by another channel's solo.
    public func isAudible(channel: Int, bus: Int) -> Bool {
        let send = self[channel, bus]
        return !send.isMuted && (send.isSoloed || !hasSolo(inMix: bus))
    }

    /// What the matrix has to apply from a channel to a bus, in dB.
    /// `monoMixPairs` are stereo mixes folded to mono.
    public func gain(channel: Int, bus: Int, monoMixPairs: Set<Int> = []) -> Double {
        guard isAudible(channel: channel, bus: bus) else { return MixGain.floorDb }
        return unmutedGain(channel: channel, bus: bus, mono: monoMixPairs.contains(bus / 2))
    }

    private func unmutedGain(channel: Int, bus: Int, mono: Bool = false) -> Double {
        let level = self[channel, bus].level
        let sides = sideFactors(channel: channel, bus: bus)
        let factor: Double
        if mono && isStereoMix(bus) {
            factor = (sides.left + sides.right) / 2
        } else {
            factor = bus.isMultiple(of: 2) ? sides.left : sides.right
        }
        return MixGain.sum(level, MixGain.db(factor: factor))
    }

    /// How a channel's signal is spread over the two buses, before its fader.
    private func sideFactors(channel: Int, bus: Int) -> MixGain.Sides {
        let send = self[channel, bus]
        guard isStereoMix(bus) else {
            // A mono mix takes half of each side of a stereo pair.
            let factor = isLinked(channel) ? 0.5 : 1
            return .init(left: factor, right: factor)
        }
        let pan = MixGain.panFactors(send.pan)
        guard isLinked(channel) else { return pan }
        let width = MixGain.widthFactors(send.width)
        return channel.isMultiple(of: 2)
            ? .init(left: width.own * pan.left, right: width.other * pan.right)
            : .init(left: width.other * pan.left, right: width.own * pan.right)
    }

    // MARK: - Changing pairs

    /// Make a channel and its neighbour one stereo strip: full width, centred,
    /// at the quieter of the two levels.  If only one of them is in use, its
    /// source is joined by the other one of its pair.
    public mutating func link(channel: Int) {
        let left = Self.leftOfPair(channel), right = left + 1
        guard canLink(channel), !isLinked(channel) else { return }
        if let (used, pair) = pairToComplete(channel) {
            channels[left] = channels[used]
            channels[left].source = pair.left
            channels[right] = channels[left]
            channels[right].source = pair.right
            channels[right].name = ""
            channels[right].color = nil
        }
        for bus in mixes.indices {
            let l = channels[left].sends[bus], r = channels[right].sends[bus]
            channels[left].sends[bus] = Send(level: min(l.level, r.level),
                                             isMuted: l.isMuted || r.isMuted,
                                             isSoloed: l.isSoloed || r.isSoloed)
        }
        linkedChannels.insert(left)
        clearHiddenSends()
    }

    /// Whether a channel and its neighbour are a stereo strip or can become
    /// one: not if the source that's missing is on another channel.
    public func canLink(_ channel: Int) -> Bool {
        if isLinked(channel) { return true }
        guard let (used, pair) = pairToComplete(channel) else { return true }
        return !isInUse(channels[used].source == pair.left ? pair.right : pair.left)
    }

    /// If only one of a channel and its neighbour is in use: which one, and
    /// the stereo pair its source belongs to.
    private func pairToComplete(_ channel: Int) -> (used: Int, pair: StereoSourcePair)? {
        let left = Self.leftOfPair(channel), used = [left, left + 1].filter { channels[$0].source != .off }
        guard used.count == 1, let pair = channels[used[0]].source.stereoPair else { return nil }
        return (used[0], pair)
    }

    /// Split a linked pair into two channels that sound the same as before.
    public mutating func unlink(channel: Int) {
        let left = Self.leftOfPair(channel)
        guard linkedChannels.contains(left) else { return }
        let before = self
        linkedChannels.remove(left)
        for ch in [left, left + 1] {
            for bus in mixes.indices { channels[ch].sends[bus] = before.unlinkedSend(channel: ch, bus: bus) }
        }
        clearHiddenSends()
    }

    /// The settings that give one channel of a linked pair the gains it has.
    private func unlinkedSend(channel: Int, bus: Int) -> Send {
        var send = self[channel, bus]
        let sides = sideFactors(channel: channel, bus: bus)
        // Worked out at 0 dB, so a fader that's off keeps its pan.
        let shape = MixGain.levelAndPan(leftDb: MixGain.db(factor: sides.left),
                                        rightDb: MixGain.db(factor: sides.right))
        send.level = MixGain.sum(send.level, shape.level)
        send.pan = shape.pan
        send.width = 1
        return send
    }

    /// Use a stereo mix as two mono mixes.  Single channels keep their gains.
    public mutating func splitMix(pair: Int) {
        let left = pair * 2, right = left + 1
        guard mixes.indices.contains(right), !splitMixPairs.contains(pair) else { return }
        let before = self
        for ch in strips {
            for bus in [left, right] {
                var send = before[ch, bus]
                if !isLinked(ch) { send.level = before.unmutedGain(channel: ch, bus: bus) }
                send.pan = 0
                send.width = 1
                channels[ch].sends[bus] = send
            }
        }
        splitMixPairs.insert(pair)
    }

    /// Whether joining two mono mixes would lose settings of the right one.
    public func joiningLosesSettings(pair: Int) -> Bool {
        splitMixPairs.contains(pair) && strips.contains { channels[$0].sends[pair * 2] != channels[$0].sends[pair * 2 + 1] }
    }

    /// Make two mono mixes one stereo mix with the left one's settings.
    public mutating func joinMix(pair: Int) {
        splitMixPairs.remove(pair)
        clearHiddenSends()
    }

    /// Reset the settings of the half of each pair that isn't used.
    mutating func clearHiddenSends() {
        for ch in channels.indices {
            for bus in mixes.indices where strip(of: ch) != ch || mix(of: bus) != bus {
                channels[ch].sends[bus] = Send()
            }
        }
    }

    // MARK: - Sources

    /// Keep only the first channel with each source.
    mutating func removeDuplicateSources() {
        var seen = Set<SignalSource>()
        for ch in channels.indices where channels[ch].source != .off {
            if !seen.insert(channels[ch].source).inserted { channels[ch].source = .off }
        }
    }

    /// Link two channels that already sound like one stereo strip: hard left
    /// and right with the same switches, in every mix.  Different levels
    /// become balance, so every gain stays as it is.  False if they don't.
    mutating func linkIfPlainStereo(left: Int) -> Bool {
        let right = left + 1
        let isPlain = mixTabs.allSatisfy {
            let l = channels[left].sends[$0], r = channels[right].sends[$0]
            return MixGain.db(factor: 1 + l.pan) <= MixGain.floorDb && MixGain.db(factor: 1 - r.pan) <= MixGain.floorDb && l.isMuted == r.isMuted && l.isSoloed == r.isSoloed
        }
        guard isPlain else { return false }
        for bus in mixTabs {
            let merged = MixGain.levelAndPan(leftDb: channels[left].sends[bus].level,
                                             rightDb: channels[right].sends[bus].level)
            channels[left].sends[bus].level = merged.level
            channels[left].sends[bus].pan = merged.pan
        }
        linkedChannels.insert(left)
        clearHiddenSends()
        return true
    }

    /// Feed a strip.  For a linked pair `source` is the left one of two.  A
    /// channel that had it gets what this one had.
    public mutating func setStripSource(_ source: SignalSource, channel: Int) {
        swapSource(source, channel: strip(of: channel))
        if isLinked(channel) { swapSource(source.stereoRightPartner ?? .off, channel: strip(of: channel) + 1) }
    }

    private mutating func swapSource(_ source: SignalSource, channel: Int) {
        let old = channels[channel].source
        let other = source == .off ? nil : channels.firstIndex { $0.source == source }
        channels[channel].source = source
        if let other, other != channel { channels[other].source = old }
    }

    // MARK: - Adding and removing

    /// Strips with a source, sorted by it.  The others are free channels.
    public var usedStrips: [Int] {
        let order = SignalSource.kinds.flatMap(\.sources)
        return strips.compactMap { strip in
            sources(ofStrip: strip).compactMap(order.firstIndex).min().map { (strip, $0) }
        }
        .sorted { $0.1 < $1.1 }.map(\.0)
    }

    public func isInUse(_ source: SignalSource) -> Bool { channels.contains { $0.source == source } }

    /// Where a new strip goes: two free channels that can be linked, or one,
    /// if possible beside one in use, to keep pairs free.
    public func freeChannel(isStereo: Bool) -> Int? {
        func isFree(_ channel: Int) -> Bool { channels[channel].source == .off && !(isLinked(channel) && !isPairFree(channel)) }
        func isPairFree(_ channel: Int) -> Bool {
            let left = Self.leftOfPair(channel)
            return channels[left].source == .off && channels[left + 1].source == .off
        }
        if isStereo { return channels.indices.first { $0.isMultiple(of: 2) && isPairFree($0) } }
        return channels.indices.first { isFree($0) && !isPairFree($0) } ?? channels.indices.first(where: isFree)
    }

    /// A new strip for a source, or for the stereo pair it's the left one of,
    /// at 0 dB in every mix.  nil if there's no free channel.
    public mutating func addStrip(_ source: SignalSource, isStereo: Bool) -> Int? {
        let sources = isStereo ? [source, source.stereoRightPartner ?? .off] : [source]
        guard !sources.contains(where: { $0 == .off || isInUse($0) }), let channel = freeChannel(isStereo: isStereo) else { return nil }
        linkedChannels.remove(Self.leftOfPair(channel))
        for (offset, source) in sources.enumerated() {
            clear(channel + offset)
            channels[channel + offset].source = source
        }
        if isStereo { linkedChannels.insert(channel) }
        return channel
    }

    public mutating func removeStrip(_ channel: Int) {
        let removed = channels(ofStrip: channel)
        linkedChannels.remove(removed[0])
        removed.forEach { clear($0) }
    }

    private mutating func clear(_ channel: Int) {
        channels[channel] = Channel(sends: Array(repeating: Send(), count: mixes.count))
    }

    /// One source, or both of a linked pair.
    public func sources(ofStrip channel: Int) -> [SignalSource] {
        channels(ofStrip: channel).map { channels[$0].source }
    }

    // MARK: - Titles

    /// "Analog 1", "DAW 1+2", "Analog 1 / DAW 4", "Off"
    public func sourceTitle(ofChannel channel: Int) -> String {
        let sources = sources(ofStrip: channel)
        guard sources.count == 2, sources != [.off, .off] else { return sources[0].displayName }
        if sources[0].stereoRightPartner == sources[1] {
            return StereoSourcePair(left: sources[0], right: sources[1]).name
        }
        return sources.map(\.displayName).joined(separator: " / ")
    }

    /// "3", or "3+4" for a linked pair.
    public func number(ofStrip channel: Int) -> String {
        isLinked(channel) ? Self.pairNumber(of: channel) : "\(channel + 1)"
    }

    /// "3+4" for either of the two.
    public static func pairNumber(of index: Int) -> String {
        "\(leftOfPair(index) + 1)+\(leftOfPair(index) + 2)"
    }

    /// The name given to a strip, or else its source.
    public func title(ofChannel channel: Int) -> String {
        let left = strip(of: channel)
        if !channels[left].name.isEmpty { return channels[left].name }
        return sources(ofStrip: channel).allSatisfy { $0 == .off } ? "Ch \(left + 1)" : sourceTitle(ofChannel: channel)
    }

    // MARK: - Copying

    /// Give a mix the settings of another one of the same kind.
    public mutating func copyMix(from source: Int, to destination: Int) {
        guard isStereoMix(source) == isStereoMix(destination), mix(of: source) != mix(of: destination)
        else { return }
        for ch in strips { self[ch, destination] = self[ch, source] }
    }

    /// This setup with what it leaves open taken from another one: outputs
    /// that aren't set, and mix names, mix colours and channel colours if it
    /// has none at all (presets from before those existed).
    public func filled(from other: MixerSetup) -> MixerSetup {
        guard productID == other.productID else { return self }
        var result = self
        result.outputs.merge(other.outputs) { own, _ in own }
        if mixes.allSatisfy({ $0 == Mix() }) { result.mixes = other.mixes }
        if channels.allSatisfy({ $0.color == nil }) {
            for ch in channels.indices { result.channels[ch].color = other.channels[ch].color }
        }
        return result
    }
}

// Missing values get their default, so setups saved before a setting existed
// still load.
extension MixerSetup.Send {
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(level: try values.decodeIfPresent(Double.self, forKey: .level) ?? 0,
                  pan: try values.decodeIfPresent(Double.self, forKey: .pan) ?? 0,
                  width: try values.decodeIfPresent(Double.self, forKey: .width) ?? 1,
                  isMuted: try values.decodeIfPresent(Bool.self, forKey: .isMuted) ?? false,
                  isSoloed: try values.decodeIfPresent(Bool.self, forKey: .isSoloed) ?? false)
    }
}

extension MixerSetup.Channel {
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        source = try values.decodeIfPresent(SignalSource.self, forKey: .source) ?? .off
        name = try values.decodeIfPresent(String.self, forKey: .name) ?? ""
        color = try values.decodeIfPresent(Int.self, forKey: .color)
        sends = try values.decode([MixerSetup.Send].self, forKey: .sends)
    }
}

extension MixerSetup.Mix {
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        name = try values.decodeIfPresent(String.self, forKey: .name) ?? ""
        color = try values.decodeIfPresent(Int.self, forKey: .color)
    }
}

extension SignalSource: Codable {}
extension MixBus: Codable {}
