import AppKit
import Observation
import ScarlettCore

/// Whether a Scarlett is there and usable.
public enum ConnectionState: Equatable {
    case waiting                          // nothing plugged in yet
    case connected
    case disconnected(String)             // was connected; the reason, for display
    case unsupported(DeviceProfile)       // a Focusrite this build can't drive
    case noSoftwareMixer(String)          // a model without a mixer (e.g. 2i4), by name

    /// The device on the bus is one this build won't drive, so retrying
    /// can't help until it's swapped for another.
    var isTerminalForThisDevice: Bool {
        switch self {
        case .unsupported, .noSoftwareMixer: return true
        default:                             return false
        }
    }
}

/// The app's model of the connected Scarlett.  The areas are in extensions:
/// connection, meters, mixer, outputs, inputs and presets.
@MainActor
@Observable
final class MixerState {
    // MARK: - Connection
    var connection: ConnectionState = .waiting
    /// The connected model, or the last one, so the window keeps its shape
    /// when it's unplugged.  Nothing is saved or sent under it.
    var profile: DeviceProfile
    /// Focusrite's firmware build number.
    var firmware: Int?
    /// nil when the unit reports none (some 1st-gen units have no serial).
    var serial: String?
    @ObservationIgnored var device: ScarlettDevice?
    /// Sends changes to the connected interface.
    @ObservationIgnored var sync: DeviceSync?
    var isConnected: Bool { connection == .connected }

    /// The connected model, or else the last one; nil if there was none.
    var knownProfile: DeviceProfile? {
        switch connection {
        case .connected:                return profile
        case .waiting, .disconnected:   return store.lastModel
        case .unsupported(let profile): return profile
        case .noSoftwareMixer:          return nil
        }
    }
    /// Its name, for headings.
    var modelTitle: String {
        if case .noSoftwareMixer(let name) = connection { return name }
        return knownProfile?.modelName ?? "Scarlett MixControl"
    }
    /// Why there's nothing to control, in a word or two.
    var notConnectedText: String {
        switch connection {
        case .unsupported:     return "Not supported"
        case .noSoftwareMixer: return "No software mixer"
        default:               return "Not connected"
        }
    }

    // MARK: - Mixer
    /// nil: this Scarlett can't report its levels and nothing was set up yet,
    /// so there's nothing to show, save or send.  Change it with `edit`.
    var setup: MixerSetup?
    /// Stereo mixes folded to mono, by pair.  Not saved.
    var monoMixPairs: Set<Int> = []
    /// The mix in view, as a bus (0-based).
    var selectedMix = 0 {
        didSet { if isConnected, selectedMix != oldValue { store.save(selectedMix: selectedMix, for: profile) } }
    }
    /// Selected strips, by channel.
    var selection: Set<Int> = []
    @ObservationIgnored var selectionAnchor: Int?
    /// Strips shown or hidden by choice, and pinned ones; see `isShown`.
    var shownChannels: [Int: Bool] = [:]
    var pinnedChannels: Set<Int> = []
    var history = UndoHistory<Undoable>()
    /// Ask whether to load the standard setup.
    var showFirstLaunchPrompt = false
    @ObservationIgnored var saveTask: Task<Void, Never>?

    // MARK: - Outputs
    /// Fader of each output pair, by the route number of its left side.
    /// Dim and the 18i20's front panel Mute don't move it.  Missing: not
    /// known, so Dim and the front panel leave it alone.
    var pairAttens: [UInt16: Double] = [:]
    var outputMutes: [UInt16: Bool] = [:]
    var masterMuted = false
    var dimEnabled = false
    /// The 18i20's front panel; nil on other models.
    var hwMonitor: HardwareMonitorState?
    /// Whether the 18i20's knob, Dim and Mute work on Monitor.
    var frontPanelControlsMonitor: Bool {
        didSet {
            store.save(frontPanelControlsMonitor: frontPanelControlsMonitor)
            sendLevel(ofPair: monitorPairLeftWValue)
        }
    }
    var visiblePairLabels: Set<String> = []
    var menuBarPairLabels: Set<String> = []
    /// Whether the Mac's volume keys work on the pair with this label.
    var volumeKeysEnabled: Bool { didSet { store.save(volumeKeysEnabled: volumeKeysEnabled) } }
    var volumeKeyPairLabel = ""
    /// Where the Mac plays sound.
    var soundOutput: SoundOutput?
    @ObservationIgnored var volumeKeys: VolumeKeys?

    // MARK: - Inputs and clock
    /// Analog inputs (1-based) with the switch on.
    var instrumentInputs: Set<Int> = []
    var highGainInputs: Set<Int> = []
    var paddedInputs: Set<Int> = []
    /// What the Mac records, by USB input (0-based).  Missing: not known.
    var usbInputs: [Int: MixBus] = [:]
    /// USB inputs macOS offers; the model's own number until it says.
    var visibleUSBInputCount = 0
    var clock: ClockSource = .internalClock
    var sampleRate: UInt32 = 48000
    var syncLocked = false

    // MARK: - Presets
    var presets: [ScarlettPreset] = []
    /// What was last loaded on this model.
    var loadedPreset: LoadedPreset?

    // MARK: - Meters
    /// Changes many times a second, so only `meters` show it: SwiftUI isn't told.
    @ObservationIgnored var peaks: PeakReading = .empty
    @ObservationIgnored let meters = NSHashTable<MeterView>.weakObjects()
    /// The highest since the last clear.
    var peaksMax: PeakReading = .empty
    /// The same for what each output played, after its fader.
    var outputPeaks: [UInt16: Double] = [:]
    /// Outputs whose source clipped while they played it.
    var clippedOutputs: Set<UInt16> = []
    /// The last meter read failed.
    var metersStale = false

    /// Newest first.
    private(set) var deviceEvents: [DeviceEvent] = []

    /// macOS lists this Scarlett as an audio device.
    @ObservationIgnored var isInCoreAudio = false

    @ObservationIgnored let store: SetupStore
    /// Opens the model with this product ID, or another one if it isn't there.
    @ObservationIgnored let openDevice: (UInt16) throws -> ScarlettDevice

    /// Tests pass `autoConnect: false`, their own preferences and a device
    /// with a fake transport, then call `attemptConnect()` themselves.
    init(autoConnect: Bool = true,
         defaults: UserDefaults = .standard,
         openDevice: @escaping (UInt16) throws -> ScarlettDevice = {
             try ScarlettDevice(preferring: $0, writesAllowed: AppInfo.interfaceWritesAllowed)
         }) {
        store = SetupStore(defaults: defaults)
        self.openDevice = openDevice
        profile = store.lastModel ?? .scarlett8i6
        let saved = store.presets()
        presets = saved.readable
        frontPanelControlsMonitor = store.frontPanelControlsMonitor
        volumeKeysEnabled = store.volumeKeysEnabled
        if saved.skipped > 0 { logEvent(.warning, "Presets", "\(saved.skipped) saved presets can't be read and aren't shown") }
        guard autoConnect else { return }
        watchAudioDevices()
        volumeKeys = VolumeKeys(state: self, onPress: VolumeBarPanel(state: self).show)
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.finishSending() }
        }
        // Deferred so the window can appear before the first reads.  Started
        // here, not by a view: the app also runs with no window open.
        Task { await runMeters() }
    }

    /// Save and send what's still waiting.
    func finishSending() {
        saveNow()
        sync?.waitUntilSent()
    }

    func logEvent(_ severity: DeviceEvent.Severity, _ category: String, _ message: String) {
        deviceEvents.insert(DeviceEvent(timestamp: Date(), severity: severity,
                                        category: category, message: message), at: 0)
        if deviceEvents.count > 100 { deviceEvents.removeLast() }
    }

    func clearDeviceEvents() { deviceEvents = [] }
}
