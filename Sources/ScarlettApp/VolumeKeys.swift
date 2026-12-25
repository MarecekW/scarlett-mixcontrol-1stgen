import AppKit

/// Listens for the Mac's volume keys while they're ours.  It only listens, so
/// it needs no permission; macOS still gets every key.
@MainActor
final class VolumeKeys {
    private unowned let state: MixerState
    private let onPress: () -> Void
    private var monitors: [Any] = []
    var isListening: Bool { !monitors.isEmpty }
    private var lastEvent: TimeInterval = 0
    /// Held keys pile up while the app waits for the interface.  Taken all at
    /// once, they would make the level jump.
    static let maxAge: TimeInterval = 0.3

    init(state: MixerState, onPress: @escaping () -> Void) {
        self.state = state
        self.onPress = onPress
        let readOutput: @MainActor () -> Void = { [weak state] in
            state?.soundOutput = AudioDevice.defaultOutput.map {
                SoundOutput(name: $0.name ?? "", isUSB: $0.isUSB, hasVolume: $0.hasVolume)
            }
        }
        readOutput()
        AudioDevice.onDefaultOutputChange(readOutput)
        update()
    }

    /// Runs again whenever something it depends on changes.
    private func update() {
        let isOurs = withObservationTracking { state.usesVolumeKeys } onChange: { [weak self] in
            Task { @MainActor in self?.update() }
        }
        guard isOurs != isListening else { return }
        monitors.forEach(NSEvent.removeMonitor)
        // The local one gets the keys even while another app is in front
        // (macOS 27.3), but only the global one is documented to.
        monitors = !isOurs ? [] : [
            NSEvent.addLocalMonitorForEvents(matching: .systemDefined) { [weak self] event in
                self?.handle(event)
                return event
            },
            NSEvent.addGlobalMonitorForEvents(matching: .systemDefined) { [weak self] in self?.handle($0) },
        ].compactMap { $0 }
    }

    func handle(_ event: NSEvent) {
        // Both monitors may get the same key.
        guard let press = VolumeKeyPress(event), event.timestamp > lastEvent else { return }
        lastEvent = event.timestamp
        guard ProcessInfo.processInfo.systemUptime - event.timestamp < Self.maxAge, state.usesVolumeKeys else { return }
        state.press(press)
        onPress()
    }
}

extension VolumeKeyPress {
    /// nil for anything else, for a key let go, and for ⌥ with a key, which
    /// opens the Sound settings.
    init?(_ event: NSEvent) {
        // Mouse buttons come as this type too, with another subtype.
        guard event.type == .systemDefined, event.subtype.rawValue == NX_SUBTYPE_AUX_CONTROL_BUTTONS,
              (event.data1 >> 8) & 0xff == NX_KEYDOWN else { return nil }
        switch Int32((event.data1 >> 16) & 0xffff) {
        case NX_KEYTYPE_SOUND_UP:   key = .up
        case NX_KEYTYPE_SOUND_DOWN: key = .down
        case NX_KEYTYPE_MUTE:       key = .mute
        default:                    return nil
        }
        let modifiers = event.modifierFlags.intersection([.shift, .option, .control, .command])
        guard modifiers != .option else { return nil }
        isRepeat = event.data1 & 1 != 0
        isFine = modifiers.isSuperset(of: [.shift, .option])
    }
}
