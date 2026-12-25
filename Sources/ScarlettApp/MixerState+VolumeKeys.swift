import ScarlettCore

/// A press of one of the Mac's volume keys.
struct VolumeKeyPress: Equatable {
    enum Key { case up, down, mute }
    var key: Key
    /// Sent again because it's held down.
    var isRepeat = false
    /// ⇧⌥: a quarter of a step.
    var isFine = false
}

extension MixerState {
    /// What the volume keys work on.
    var volumeKeyPair: OutputPair? { menuBarEligibleGroups.first { $0.label == volumeKeyPairLabel } }

    func userSetVolumeKeyPair(label: String) {
        volumeKeyPairLabel = label
        store.save(volumeKeyOutput: label, for: profile)
    }

    /// Not an undo step: the keys are mostly pressed in other apps.
    func press(_ press: VolumeKeyPress) {
        // Raising a level nobody hears would be a loud surprise later.
        guard isConnected, let pair = volumeKeyPair, !isMutedElsewhere(pair),
              let left = pair.outputs.first?.wValue, let level = pairAttens[left] else { return }
        if press.key == .mute {
            if !press.isRepeat { toggleMute(pair) }
            return
        }
        let new = LevelScale.output.stepped(level, press.key == .up ? 1 : -1, of: press.isFine ? 64 : 16)
        applyPairAtten(leftWValue: left, db: new)
        history.amendStart { $0.outputLevels[left] = new }
        if press.key == .up, isMuted(pair) { toggleMute(pair) }
    }
}
