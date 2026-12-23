import ScarlettCore

extension MixerState {
    /// What undo covers.
    struct Undoable: Equatable {
        var setup: MixerSetup?
        var outputLevels: [UInt16: Double]
        var usbInputs: [Int: MixBus]
        var loadedPreset: LoadedPreset?
    }

    private var undoable: Undoable {
        Undoable(setup: setup, outputLevels: pairAttens, usbInputs: usbInputs, loadedPreset: loadedPreset)
    }

    /// Make all of `change` one undo step.
    func asOneStep<Result>(_ change: () throws -> Result) rethrows -> Result {
        history.begin(undoable)
        defer { endStep() }
        return try change()
    }

    /// The same for a drag: true when it begins, false when it's over.
    func setEditing(_ isEditing: Bool) {
        isEditing ? history.begin(undoable) : endStep()
    }

    /// There's no way back to not having a setup.
    private func endStep() {
        history.end(undoable, isUndoable: history.start?.setup != nil || setup == nil)
    }

    func clearUndo() { history.clear(undoable) }

    var canUndo: Bool { !history.undoSteps.isEmpty }
    var canRedo: Bool { !history.redoSteps.isEmpty }

    func undo() {
        guard let step = history.undo() else { return }
        go(from: step.after, to: step.before)
    }

    func redo() {
        guard let step = history.redo() else { return }
        go(from: step.before, to: step.after)
    }

    /// Change only what the step changed.  Output levels that have moved since
    /// by other means, such as the 18i20's knob, mustn't jump back.
    private func go(from old: Undoable, to new: Undoable) {
        if new.setup != old.setup, let setup = new.setup { applySetup(setup) }
        for (output, level) in new.outputLevels where old.outputLevels[output] != level && pairAttens[output] == old.outputLevels[output] {
            applyPairAtten(leftWValue: output, db: level)
        }
        let inputs = new.usbInputs.filter { old.usbInputs[$0.key] != $0.value }
        if !inputs.isEmpty { applyUSBInputs(inputs) }
        if new.loadedPreset != old.loadedPreset { setLoadedPreset(new.loadedPreset) }
    }
}
