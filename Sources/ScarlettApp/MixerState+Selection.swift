import ScarlettCore

extension MixerState {
    // MARK: - Selecting

    /// Click on a strip: selects it, or clears a selection of only that one.
    /// Cmd adds or removes it, Shift selects everything from the last one.
    func select(channel: Int, adding: Bool = false, through: Bool = false, in visible: [Int]) {
        if adding {
            selection.formSymmetricDifference([channel])
            selectionAnchor = channel
        } else if through, let anchor = selectionAnchor.flatMap(visible.firstIndex), let end = visible.firstIndex(of: channel) {
            selection = Set(visible[min(anchor, end)...max(anchor, end)])
        } else {
            selection = selection == [channel] ? [] : [channel]
            selectionAnchor = channel
        }
    }

    /// The channels an action on this one applies to: all selected ones if
    /// it's among several.
    func targets(of channel: Int) -> [Int] {
        guard let setup else { return [] }
        let strip = setup.strip(of: channel)
        return selection.contains(strip) && selection.count > 1 ? setup.strips.filter(selection.contains) : [strip]
    }

    // MARK: - Actions on strips

    /// Change the settings of a strip, and of those selected with it, in a mix.
    func editSends(of channel: Int, mix: Int, _ change: (inout MixerSetup.Send) -> Void) {
        let channels = targets(of: channel)
        edit { setup in for channel in channels { change(&setup[channel, mix]) } }
    }

    /// Move a fader, and those selected with it by as much.
    func setLevel(_ db: Double, channel: Int, mix: Int) {
        guard let start = history.start?.setup ?? setup else { return }
        let from = start[channel, mix].level
        // From off there's no distance to move the others by.
        let distance = from > MixGain.floorDb ? db - from : 0
        let channels = targets(of: channel)
        edit { setup in
            for other in channels {
                let level = start[other, mix].level
                guard level > MixGain.floorDb else { continue }
                setup[other, mix].level = LevelScale.channel.clamped(level + distance)
            }
            setup[channel, mix].level = LevelScale.channel.clamped(db)
        }
    }

    func toggleMute(channel: Int, mix: Int) {
        guard let isMuted = setup?[channel, mix].isMuted else { return }
        editSends(of: channel, mix: mix) { $0.isMuted = !isMuted }
    }

    func setMuteInAllMixes(_ isMuted: Bool, channel: Int) {
        let channels = targets(of: channel)
        edit { setup in
            for channel in channels { for mix in setup.mixTabs { setup[channel, mix].isMuted = isMuted } }
        }
    }

    func clearMutes(inMix mix: Int) {
        edit { setup in for strip in setup.strips { setup[strip, mix].isMuted = false } }
    }

    func toggleSolo(channel: Int, mix: Int) {
        guard let isSoloed = setup?[channel, mix].isSoloed else { return }
        editSends(of: channel, mix: mix) { $0.isSoloed = !isSoloed }
    }

    func soloOnly(channel: Int, mix: Int) {
        let channels = targets(of: channel)
        edit { setup in for strip in setup.strips { setup[strip, mix].isSoloed = channels.contains(strip) } }
    }

    func clearSolos(inMix mix: Int) {
        edit { setup in for strip in setup.strips { setup[strip, mix].isSoloed = false } }
    }

    /// Give other mixes the same level, or the same pan and width.
    func copySends(of channel: Int, from mix: Int, to destinations: [Int],
                   _ copy: (_ from: MixerSetup.Send, _ to: inout MixerSetup.Send) -> Void) {
        let channels = targets(of: channel)
        edit { setup in
            for channel in channels {
                for other in destinations { copy(setup[channel, mix], &setup[channel, other]) }
            }
        }
    }

    func setColor(_ color: Int?, channel: Int) {
        let channels = targets(of: channel)
        edit { setup in for channel in channels { setup.channels[channel].color = color } }
    }

    /// Settings back to the start in every mix; source, name and colour stay.
    func resetChannel(_ channel: Int) {
        let channels = targets(of: channel)
        edit { setup in
            for channel in channels { for mix in setup.mixTabs { setup[channel, mix] = .init() } }
        }
    }

    func toggleLink(channel: Int) {
        edit { $0.isLinked(channel) ? $0.unlink(channel: channel) : $0.link(channel: channel) }
    }
}
