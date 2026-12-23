import ScarlettCore

/// Which strips are on show.  Hiding one never changes how it sounds.
/// Kept for each channel, and a linked pair is on show, or pinned, if either
/// side is: links also change with undo and presets.
extension MixerState {
    /// As chosen; otherwise analog inputs and playback.  Never a free channel.
    func isShown(_ channel: Int) -> Bool {
        guard let setup, setup.sources(ofStrip: channel).contains(where: { $0 != .off }) else { return false }
        return setup.channels(ofStrip: channel).contains {
            let source = setup.channels[$0].source
            return shownChannels[$0] ?? (source.isPlayback || source.analogInput != nil)
        }
    }

    /// For a setup that didn't start here, but in an older version or on the
    /// interface: every channel in use is in view, so nothing sounds unseen.
    func showUsedChannels() {
        guard let setup else { return }
        setShown(true, channels: setup.usedStrips)
    }

    func isPinned(_ channel: Int) -> Bool { !pinnedChannels.isDisjoint(with: sides(of: [channel])) }

    private func sides(of strips: [Int]) -> [Int] { strips.flatMap { setup?.channels(ofStrip: $0) ?? [$0] } }

    /// Strips on show, in the order they're drawn: pinned ones first.
    var pinnedStrips: [Int] { (setup?.usedStrips ?? []).filter { isShown($0) && isPinned($0) } }
    var otherStrips: [Int] { (setup?.usedStrips ?? []).filter { isShown($0) && !isPinned($0) } }

    func setShown(_ isShown: Bool, channels: [Int]) {
        for channel in sides(of: channels) { shownChannels[channel] = isShown }
        if !isShown { selection.subtract(channels) }
        store.save(shownChannels: shownChannels, for: profile)
    }

    func togglePin(channel: Int) {
        let channels = targets(of: channel)
        if isPinned(channel) {
            pinnedChannels.subtract(sides(of: channels))
        } else {
            pinnedChannels.formUnion(sides(of: channels))
            setShown(true, channels: channels)
        }
        store.save(pinnedChannels: pinnedChannels, for: profile)
    }

    /// Feed a strip.  Whatever the source, it stays in view, and so does one
    /// it swaps sources with.
    func setStripSource(_ source: SignalSource, channel: Int) {
        setShown(true, channels: pinnedStrips + otherStrips + [channel])
        edit { $0.setStripSource(source, channel: channel) }
    }

    // MARK: - Adding and removing

    /// Returns the new strip, already selected.
    @discardableResult
    func addChannel(_ source: SignalSource, isStereo: Bool) -> Int? {
        unpinFreeChannels()
        var added: Int?
        edit { added = $0.addStrip(source, isStereo: isStereo) }
        guard let added else { return nil }
        setShown(true, channels: [added])
        select(only: added)
        return added
    }

    func removeChannels(_ channel: Int) {
        let channels = targets(of: channel)
        edit { setup in channels.forEach { setup.removeStrip($0) } }
    }

    /// Before they're used for something else.  Removed channels stay pinned
    /// until then, for undo.
    func unpinFreeChannels() {
        guard let setup else { return }
        pinnedChannels = pinnedChannels.filter { setup.channels[$0].source != .off }
        store.save(pinnedChannels: pinnedChannels, for: profile)
    }

    /// A strip that isn't on show silences others in a mix.
    func hasHiddenSolo(inMix mix: Int) -> Bool {
        guard let setup else { return false }
        return setup.strips.contains { setup[$0, mix].isSoloed && !isShown($0) }
    }

    /// Instead of strips, if none is on show.
    var noStripsText: String {
        setup?.usedStrips.isEmpty == false ? "Every channel is hidden. Show some in the mixer's channel list."
                                           : "No channels yet. Add some in the mixer's channel list."
    }

    struct StripGroup: Identifiable {
        let title: String
        let strips: [Int]
        var id: String { title }
    }

    /// Strips by kind of source: "Analog", "DAW", …
    var stripGroups: [StripGroup] {
        guard let setup else { return [] }
        return SignalSource.kinds.compactMap { kind in
            let strips = setup.usedStrips.filter {
                setup.sources(ofStrip: $0).first { $0 != .off }.map(kind.sources.contains) == true
            }
            return strips.isEmpty ? nil : StripGroup(title: kind.name, strips: strips)
        }
    }
}
