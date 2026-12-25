import Foundation
import IOKit
import ScarlettCore

extension MixerState {
    /// Look for a Scarlett and open it.  Safe to call again and again.
    func attemptConnect() {
        let wasConnected = isConnected
        do {
            let found = try openDevice(profile.productID)
            guard found.profile.isSupported else {
                return disconnect(.unsupported(found.profile),
                                  "Detected \(found.profile.displayName), which this version can't control")
            }
            _ = try found.getClockSource()   // there, and answering
            activate(found)
        } catch ScarlettError.noSoftwareMixer(let name, _) {
            disconnect(.noSoftwareMixer(name),
                       "Detected \(name) (1st Gen), which has no software mixer", severity: .info)
        } catch ScarlettError.deviceNotFound {
            wasConnected ? disconnect(.disconnected("Device not found"), "Device went away") : disconnect(.waiting)
        } catch {
            disconnect(.disconnected("\(error)"), "Couldn't open the device: \(error)", severity: .error)
        }
    }

    /// The interface is gone or can't be used.
    func disconnect(_ state: ConnectionState, _ message: String? = nil,
                    severity: DeviceEvent.Severity = .warning) {
        guard connection != state || device != nil else { return }
        saveNow()
        sync?.stop()
        sync = nil
        device = nil
        blankMeters()
        if let message { logEvent(severity, "Connection", message) }
        connection = state
    }

    private func activate(_ device: ScarlettDevice) {
        saveNow()
        sync?.stop()
        let profile = device.profile
        self.device = device
        self.profile = profile
        store.save(lastModel: profile)
        let sync = DeviceSync(device: device) { [weak self] error in
            Task { @MainActor in self?.logEvent(.error, "USB", "Sending a change failed: \(error)") }
        }
        self.sync = sync

        firmware = device.firmwareBCD().map(Int.init)
        serial = device.serialNumber()
        monoMixPairs = []
        clearSelection()
        hwMonitor = nil
        pairAttens = [:]
        outputMutes = [:]
        masterMuted = false
        blankMeters()
        metersStale = false
        clearMaxPeaks()
        shownChannels = store.shownChannels(for: profile)
        pinnedChannels = store.pinnedChannels(for: profile)
        visiblePairLabels = store.visibleOutputs(for: profile)
        menuBarPairLabels = store.menuBarOutputs(for: profile)
        volumeKeyPairLabel = store.volumeKeyOutput(for: profile)
        loadedPreset = store.loadedPreset(for: profile)
        if case .preset(let id) = loadedPreset?.source, !presets.contains(where: { $0.id == id }) {
            setLoadedPreset(nil)   // deleted while another model was connected
        }
        isInCoreAudio = AudioDevice.named(profile.modelName) != nil
        updateVisibleUSBInputCount()

        readHardware()
        loadSetup(from: device)
        connection = .connected
        selectedMix = store.selectedMix(for: profile)
        clearUndo()

        logEvent(.info, "Connection", "Connected to \(profile.displayName)"
                 + (firmware.map { " (firmware \($0))" } ?? ""))
        if !device.writesAllowed {
            logEvent(.warning, "Connection", "Development build: changes are not sent to the interface")
        }
    }

    /// Use the saved setup, or what the interface reports, or neither.
    private func loadSetup(from device: ScarlettDevice) {
        setup = nil
        showFirstLaunchPrompt = false
        if store.setupIsUnreadable(for: profile) {
            logEvent(.error, "Setup", "The saved setup can't be read. A copy of it was kept in the preferences.")
        }
        if let saved = store.setup(for: profile) {
            setup = saved.setup
            if !saved.unlinked.isEmpty {
                let names = saved.unlinked.map { "\($0 + 1)/\($0 + 2)" }.joined(separator: ", ")
                logEvent(.info, "Setup", "Channels \(names) are no longer linked, because one stereo strip can't "
                         + "show how they were set. They sound the same.")
            }
            sendSetup(resend: true)
        } else if let reading = device.readMixer() {
            setup = MixerSetup(reading: reading, profile: profile)
            sync?.adopt { _ in reading.image }
            sendSetup()   // only what couldn't be taken as it was
        } else {
            showFirstLaunchPrompt = !store.setupQuestionAnswered(for: profile)
        }
        if !store.hasSetup(for: profile) { showUsedChannels() }
        if setup != nil { scheduleSave() }
    }

    /// Answer to the first-launch question.
    func userCompleteFirstLaunch(applyDefaults: Bool) {
        store.saveSetupQuestionAnswered(for: profile)
        showFirstLaunchPrompt = false
        if applyDefaults { userLoadStandardSetup() }
    }

    /// Read back what other software or a power cycle changed.  Models that
    /// can't report their levels keep the app's setup.  False if there's no
    /// interface.
    @discardableResult
    func userLoadFromDevice() -> Bool {
        guard let sync else { return false }
        defer { clearUndo() }
        sync.waitUntilSent()
        readHardware()
        let sent = sync.lastSent
        var read: InterfaceReading?
        sync.adopt {
            read = $0.readMixer()
            return read?.image ?? [:]
        }
        guard let reading = read else {
            logEvent(.info, "Setup", "Switches, clock and output levels reloaded. "
                     + "This Scarlett doesn't report its mixer and routing.")
            return true
        }
        if var updated = setup {
            let changed = updated.update(from: reading, lastSent: sent, profile: profile)
            monoMixPairs.subtract(changed.map { $0 / 2 })
            setup = updated
        } else {
            setup = MixerSetup(reading: reading, profile: profile)
            showUsedChannels()
            showFirstLaunchPrompt = false
        }
        sendSetup()   // only what couldn't be taken as it was
        scheduleSave()
        logEvent(.info, "Setup", "Reloaded from the interface")
        return true
    }

    /// Everything a unit of any model reports reliably.  A failed read keeps
    /// the last value.
    private func readHardware() {
        guard let device else { return }
        readClock()
        func switches(_ channels: [Int], _ read: (Int) throws -> Bool) -> Set<Int> {
            Set(channels.filter { (try? read($0)) == true })
        }
        instrumentInputs = switches(profile.impedanceChannels) { try device.getImpedance(channel: $0 - 1) == .instrument }
        highGainInputs = switches(profile.hiLoChannels) { try device.getHiLoGain(channel: $0) }
        paddedInputs = switches(profile.padChannels) { try device.getPad(channel: $0 - 1) }
        readOutputs()

        let replies = (0..<profile.usbInputCount).map { try? device.getCaptureRouteByte(channel: $0) }
        if let routing = profile.trustedRouting(replies: replies) {
            usbInputs = Dictionary(uniqueKeysWithValues: routing.enumerated().map { ($0.offset, $0.element) })
        } else {
            usbInputs = store.usbInputs(for: profile)
        }
    }

    func readClock() {
        guard let device else { return }
        if let source = try? device.getClockSource(), source != clock { clock = source }
        if let rate = try? device.getSampleRate(), rate != sampleRate { sampleRate = rate }
        if let locked = try? device.getSyncLocked(), locked != syncLocked {
            if isConnected { logEvent(locked ? .info : .warning, "Clock", locked ? "Clock locked" : "Clock lost lock") }
            syncLocked = locked
        }
    }

    // MARK: - Core Audio

    /// Catches a plug or unplug without waiting for the next poll.
    func watchAudioDevices() {
        AudioDevice.onDeviceListChange { [weak self] in
            guard let self else { return }
            let wasPresent = self.isInCoreAudio
            self.isInCoreAudio = AudioDevice.named(self.profile.modelName) != nil
            if self.isConnected, wasPresent, !self.isInCoreAudio {
                self.disconnect(.disconnected("Removed from Core Audio"), "Device disappeared from macOS")
            } else if !self.isConnected {
                self.attemptConnect()
            } else {
                self.updateVisibleUSBInputCount()
            }
        }
    }

    func updateVisibleUSBInputCount() {
        let available = AudioDevice.named(profile.modelName)?.inputChannelCount ?? profile.captureChannelCount
        visibleUSBInputCount = min(available, profile.captureChannelCount)
    }

    /// Whether the error means the device is gone rather than busy.
    static func isDisconnectError(_ error: Error) -> Bool {
        guard case ScarlettError.ioReturn(_, let code) = error else { return false }
        return [kIOReturnNoDevice, kIOReturnNotAttached, kIOReturnNotResponding, kIOReturnAborted].contains(code)
    }
}
