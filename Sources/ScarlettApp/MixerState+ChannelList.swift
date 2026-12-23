import ScarlettCore

/// Which strips are on show.  Hiding one never changes how it sounds.
extension MixerState {
    /// As chosen; otherwise analog inputs and playback.
    func isShown(_ channel: Int) -> Bool {
        guard let setup else { return false }
        return shownChannels[setup.strip(of: channel)]
            ?? setup.sources(ofStrip: channel).contains { $0.isPlayback || $0.analogInput != nil }
    }

    /// For a setup from before channels could be hidden: every channel that's
    /// in use stays in view.
    func showUsedChannels() {
        guard let setup else { return }
        setShown(true, channels: setup.strips.filter { setup.sources(ofStrip: $0).contains { $0 != .off } })
    }

    func isPinned(_ channel: Int) -> Bool { pinnedChannels.contains(setup?.strip(of: channel) ?? channel) }

    /// Strips on show, in the order they're drawn: pinned ones first.
    var pinnedStrips: [Int] { (setup?.strips ?? []).filter { isShown($0) && isPinned($0) } }
    var otherStrips: [Int] { (setup?.strips ?? []).filter { isShown($0) && !isPinned($0) } }

    func setShown(_ isShown: Bool, channels: [Int]) {
        for channel in channels { shownChannels[channel] = isShown }
        if !isShown { selection.subtract(channels) }
        store.save(shownChannels: shownChannels, for: profile)
    }

    func togglePin(channel: Int) {
        let channels = targets(of: channel)
        if isPinned(channel) {
            pinnedChannels.subtract(channels)
        } else {
            pinnedChannels.formUnion(channels)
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
