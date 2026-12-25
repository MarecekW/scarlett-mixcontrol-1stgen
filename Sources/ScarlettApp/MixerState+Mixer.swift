import Foundation
import ScarlettCore

extension MixerState {
    /// The one way to change the setup: sends the difference and saves.
    func edit(_ change: (inout MixerSetup) -> Void) {
        guard var changed = setup else { return }
        change(&changed)
        guard changed != setup else { return }
        asOneStep { applySetup(changed) }
    }

    /// Without an undo step.
    func applySetup(_ new: MixerSetup) {
        setup = new
        selection = Set(selection.map(new.strip)).intersection(new.usedStrips)
        monoMixPairs.subtract(new.splitMixPairs)
        sendSetup()
        scheduleSave()
    }

    /// Replace the whole setup, sending all of it.
    func replaceSetup(_ new: MixerSetup) {
        setup = new
        clearSelection()
        monoMixPairs = []
        showFirstLaunchPrompt = false
        sendSetup(resend: true)
        scheduleSave()
    }

    func sendSetup(resend: Bool = false) {
        guard let setup, let sync else { return }
        let image = setup.image(for: profile, monoMixPairs: monoMixPairs)
        resend ? sync.setAndResend(image) : sync.set(image)
    }

    /// All of it again, in case other software changed the interface.
    func resendEverything() {
        sendSetup(resend: true)
        applyUSBInputs(usbInputs)
    }

    func userSendAgain() {
        resendEverything()
        logEvent(.info, "Setup", "All settings sent to the interface again")
    }

    /// Fold a stereo mix to mono for everything that plays it.
    func setMono(_ isOn: Bool, mixPair: Int) {
        guard let setup, !setup.splitMixPairs.contains(mixPair) else { return }
        if isOn { monoMixPairs.insert(mixPair) } else { monoMixPairs.remove(mixPair) }
        sendSetup()
    }

    func userLoadStandardSetup() {
        guard isConnected else { return }
        asOneStep {
            replaceSetup(.standard(for: profile))
            selectedMix = 0
            resetUSBInputs()
            markLoaded(.factoryDefault)
        }
        logEvent(.info, "Setup", "Standard setup loaded")
    }

    // MARK: - Saving

    /// Save shortly after the last change, so dragging doesn't write each step.
    func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            if !Task.isCancelled { self?.saveNow() }
        }
    }

    func saveNow() {
        guard saveTask != nil else { return }
        saveTask?.cancel()
        saveTask = nil
        if let setup { store.save(setup) }
    }

    /// Store everything in the interface, so it starts up with it.  False if
    /// that failed.
    func saveToFlash() async -> Bool {
        guard let sync else { return false }
        resendEverything()
        do {
            // Logged before saving, so it's known even if that fails.
            if let standalone = try await sync.performWhenSent({ $0.turnOnStandaloneSetting() }) {
                logEvent(standalone.failed ? .warning : .info, "Setup", standalone.description)
            }
            try await sync.performWhenSent { try $0.saveSettingsToHardware() }
            logEvent(.info, "Setup", "Saved to the interface")
            return true
        } catch {
            logEvent(.error, "Setup", "Saving to the interface failed: \(error)")
            return false
        }
    }
}
