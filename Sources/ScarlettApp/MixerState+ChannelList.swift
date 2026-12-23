import ScarlettCore

/// Which strips are on show.  Hiding one never changes how it sounds.
/// Kept for each channel, and a linked pair is on show, or pinned, if either
/// side is: links also change with undo and presets.
extension MixerState {
    /// As chosen; otherwise analog inputs and playback.
    func isShown(_ channel: Int) -> Bool {
        guard let setup else { return false }
        return setup.channels(ofStrip: channel).contains {
            let source = setup.channels[$0].source
            return shownChannels[$0] ?? (source.isPlayback || source.analogInput != nil)
        }
    }

    /// For a setup that didn't start here, but in an older version or on the
    /// interface: every channel in use is in view, so nothing sounds unseen.
    func showUsedChannels() {
        guard let setup else { return }
        setShown(true, channels: setup.strips.filter { setup.sources(ofStrip: $0).contains { $0 != .off } })
    }

    func isPinned(_ channel: Int) -> Bool { !pinnedChannels.isDisjoint(with: sides(of: [channel])) }

    private func sides(of strips: [Int]) -> [Int] { strips.flatMap { setup?.channels(ofStrip: $0) ?? [$0] } }

    /// Strips on show, in the order they're drawn: pinned ones first.
    var pinnedStrips: [Int] { (setup?.strips ?? []).filter { isShown($0) && isPinned($0) } }
    var otherStrips: [Int] { (setup?.strips ?? []).filter { isShown($0) && !isPinned($0) } }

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

    /// Feed a strip.  It stays in view, whatever the source.
    func setStripSource(_ source: SignalSource, channel: Int) {
        setShown(true, channels: [channel])
        edit { $0.setStripSource(source, channel: channel) }
    }

    /// A strip that isn't on show silences others in a mix.
    func hasHiddenSolo(inMix mix: Int) -> Bool {
        guard let setup else { return false }
        return setup.strips.contains { setup[$0, mix].isSoloed && !isShown($0) }
    }

    struct StripGroup: Identifiable {
        let title: String
        var strips: [Int]
        var id: String { title }
    }

    /// All strips by kind of source: "Analog", "DAW", … and "Unused" last.
    var stripGroups: [StripGroup] {
        guard let setup else { return [] }
        var groups: [StripGroup] = [], unused = StripGroup(title: "Unused", strips: [])
        for strip in setup.strips {
            guard let source = setup.sources(ofStrip: strip).first(where: { $0 != .off }) else {
                unused.strips.append(strip)
                continue
            }
            let kind = source.displayName.split(separator: " ").dropLast().joined(separator: " ")
            if let index = groups.firstIndex(where: { $0.title == kind }) {
                groups[index].strips.append(strip)
            } else {
                groups.append(StripGroup(title: kind, strips: [strip]))
            }
        }
        return unused.strips.isEmpty ? groups : groups + [unused]
    }
}
