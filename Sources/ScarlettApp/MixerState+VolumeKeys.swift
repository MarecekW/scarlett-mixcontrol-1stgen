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

/// Where the Mac plays sound, as far as the volume keys care.
struct SoundOutput: Equatable {
    var name: String
    var isUSB: Bool
    /// macOS changes its volume itself.
    var hasVolume: Bool
}

extension MixerState {
    /// The volume keys are ours: the Mac plays through this Scarlett, and
    /// macOS can't change its volume.  A device macOS made up of several can
    /// have the Scarlett's name too, but isn't on USB.
    var usesVolumeKeys: Bool {
        guard volumeKeysEnabled, isConnected, device?.writesAllowed == true, let output = soundOutput,
              let left = volumeKeyPair?.outputs.first?.wValue, pairAttens[left] != nil else { return false }
        return output.isUSB && !output.hasVolume && output.name.contains(profile.modelName)
    }

    /// What the volume keys work on.
    var volumeKeyPair: OutputPair? { menuBarEligibleGroups.first { $0.label == volumeKeyPairLabel } }

    func userSetVolumeKeyPair(label: String) {
        volumeKeyPairLabel = label
        store.save(volumeKeyOutput: label, for: profile)
    }

    /// Not an undo step: the keys are mostly pressed in other apps.
    func press(_ press: VolumeKeyPress) {
        // Raising a level nobody hears would be a loud surprise later.
        guard let pair = volumeKeyPair, !isMutedElsewhere(pair),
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
