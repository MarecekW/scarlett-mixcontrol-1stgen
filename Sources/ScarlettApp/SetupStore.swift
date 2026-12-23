import Foundation
import ScarlettCore

/// Monitor as last set, to tell after a restart what a low level on the
/// interface comes from.
struct MonitorLevel: Codable, Equatable {
    var fader: Double
    var isDimmed: Bool
    /// What was sent, in dB.
    var sent: Double
}

/// What the app keeps in its preferences about each model.  Data from
/// versions up to 0.3.0-beta.1 is read when there's nothing newer, and never
/// changed, so going back to one finds it as it was.
@MainActor
struct SetupStore {
    let defaults: UserDefaults

    private enum Key: String {
        case setup = "scarlett.setup.v3"
        case usbInputs = "scarlett.usbInputs.v3"
        case presets = "scarlett.presets.v3"
        case loadedPreset = "scarlett.loadedPreset.v3"
        case monitorLevel = "scarlett.monitorLevel.v1"
        case setupQuestionAnswered = "scarlett.setupQuestionAnswered.v3"
        // Unchanged since earlier versions.
        case selectedMix = "scarlett.selectedBus.v2"
        case visibleOutputs = "scarlett.visibleOutputs.v1"
        case menuBarOutputs = "scarlett.menuBarOutputs.v1"

        func of(_ profile: DeviceProfile) -> String { "\(rawValue).\(profile.productID)" }
    }

    private func read<T: Decodable>(_ type: T.Type, _ key: String) -> T? {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(type, from: $0) }
    }

    private func write(_ value: some Encodable, _ key: String) {
        if let data = try? JSONEncoder().encode(value) { defaults.set(data, forKey: key) }
    }

    // MARK: - Setup

    /// The saved setup, and the pairs that had to be unlinked to convert it.
    func setup(for profile: DeviceProfile) -> (setup: MixerSetup, unlinked: [Int])? {
        if let saved = read(MixerSetup.self, Key.setup.of(profile)), saved.isValid(for: profile) {
            return (saved, [])
        }
        return legacySetup(for: profile)
    }

    func save(_ setup: MixerSetup) {
        write(setup, "\(Key.setup.rawValue).\(setup.productID)")
    }

    private func legacySetup(for profile: DeviceProfile) -> (setup: MixerSetup, unlinked: [Int])? {
        struct Matrix: Decodable {
            var levels: [[Double]], pans: [[Double]], mutes: [Bool], solos: [Bool]
            var sources: [UInt8], names: [String], linkedLefts: [Int]
        }
        guard let matrix = read(Matrix.self, "scarlett.matrix.v2.\(profile.productID)") else { return nil }
        let routes = read([UInt16: UInt8].self, "scarlett.routes.v2.\(profile.productID)")
        return LegacyMixer(levels: matrix.levels, pans: matrix.pans, mutes: matrix.mutes, solos: matrix.solos,
                           sources: matrix.sources, names: matrix.names, linkedLefts: matrix.linkedLefts,
                           routes: routes ?? [:]).converted(for: profile)
    }

    // MARK: - USB inputs

    func usbInputs(for profile: DeviceProfile) -> [Int: MixBus] {
        var inputs = read([Int: MixBus].self, Key.usbInputs.of(profile))
        if inputs == nil, let old = read([UInt16: UInt8].self, "scarlett.captureRoutes.v2.\(profile.productID)") {
            inputs = Dictionary(uniqueKeysWithValues: old.compactMap { input, source in
                MixBus(rawValue: source).map { (Int(input), $0) }
            })
        }
        return (inputs ?? [:]).filter { input, source in
            (0..<profile.usbInputCount).contains(input) && profile.supportedWireByte(for: source) != nil
        }
    }

    func save(usbInputs: [Int: MixBus], for profile: DeviceProfile) {
        write(usbInputs, Key.usbInputs.of(profile))
    }

    // MARK: - Presets

    /// nil instead of an error, so one bad entry doesn't lose the whole list.
    private struct Readable<Value: Decodable>: Decodable {
        let value: Value?
        init(from decoder: Decoder) throws { value = try? Value(from: decoder) }
    }

    func presets() -> [ScarlettPreset] {
        if let saved = read([Readable<ScarlettPreset>].self, Key.presets.rawValue) { return saved.compactMap(\.value) }
        let old = read([Readable<LegacyPreset>].self, "scarlett.presets.v1") ?? []
        return old.compactMap { try? $0.value?.converted() }
    }

    func save(_ presets: [ScarlettPreset]) { write(presets, Key.presets.rawValue) }

    func loadedPreset(for profile: DeviceProfile) -> LoadedPreset? {
        if let saved = read(LoadedPreset.self, Key.loadedPreset.of(profile)) { return saved }
        struct Legacy: Decodable {
            struct Content: Decodable {
                var routes: [UInt16: UInt8], mixerSources: [UInt8]
                var mixerLevels: [[Double]], mixerPans: [[Double]], mixerMutes: [Bool], mixerSolos: [Bool]
                var mixerNames: [String], linkedLefts: [Int]
            }
            var source: LoadedPreset.Source
            var baseline: Content
        }
        guard let old = read(Legacy.self, "scarlett.loadedPreset.v1.\(profile.productID)") else { return nil }
        let content = old.baseline
        let mixer = LegacyMixer(levels: content.mixerLevels, pans: content.mixerPans, mutes: content.mixerMutes,
                                solos: content.mixerSolos, sources: content.mixerSources, names: content.mixerNames,
                                linkedLefts: content.linkedLefts, routes: content.routes)
        return mixer.converted(for: profile).map { LoadedPreset(source: old.source, baseline: $0.setup) }
    }

    func save(_ loaded: LoadedPreset?, for profile: DeviceProfile) {
        // An empty value, not a missing one, or the old version's comes back.
        write(loaded, Key.loadedPreset.of(profile))
    }

    // MARK: - Choices

    var frontPanelControlsMonitor: Bool {
        defaults.object(forKey: "scarlett.frontPanelControlsMonitor.v1") as? Bool ?? true
    }
    func save(frontPanelControlsMonitor: Bool) {
        defaults.set(frontPanelControlsMonitor, forKey: "scarlett.frontPanelControlsMonitor.v1")
    }

    var lastModel: DeviceProfile? {
        DeviceProfile.forProductID(UInt16(clamping: defaults.integer(forKey: "scarlett.lastModel.v1")))
    }
    func save(lastModel: DeviceProfile) {
        defaults.set(Int(lastModel.productID), forKey: "scarlett.lastModel.v1")
    }

    func monitorLevel(for profile: DeviceProfile) -> MonitorLevel? {
        read(MonitorLevel.self, Key.monitorLevel.of(profile))
    }
    func save(_ level: MonitorLevel, for profile: DeviceProfile) {
        write(level, Key.monitorLevel.of(profile))
    }

    func setupQuestionAnswered(for profile: DeviceProfile) -> Bool {
        defaults.bool(forKey: Key.setupQuestionAnswered.of(profile))
    }
    func saveSetupQuestionAnswered(for profile: DeviceProfile) {
        defaults.set(true, forKey: Key.setupQuestionAnswered.of(profile))
    }

    /// A mix bus, 0-based.
    func selectedMix(for profile: DeviceProfile) -> Int {
        let bus = defaults.integer(forKey: Key.selectedMix.of(profile))
        return (0..<profile.mixBusCount).contains(bus) ? bus : 0
    }
    func save(selectedMix: Int, for profile: DeviceProfile) {
        defaults.set(selectedMix, forKey: Key.selectedMix.of(profile))
    }

    func visibleOutputs(for profile: DeviceProfile) -> Set<String> {
        guard let saved = defaults.stringArray(forKey: Key.visibleOutputs.of(profile)) else {
            return profile.listeningPairLabels
        }
        // The 18i8's headphone pairs once had other names.
        let renamed = profile.productID == DeviceProfile.scarlett18i8.productID
            ? ["Phones": "Phones 1", "Line 5+6": "Phones 2"] : [:]
        let valid = Set(saved.map { renamed[$0] ?? $0 }).intersection(profile.physicalOutputs.map(\.pairLabel))
        return valid.isEmpty ? profile.listeningPairLabels : valid
    }
    func save(visibleOutputs: Set<String>, for profile: DeviceProfile) {
        defaults.set(visibleOutputs.sorted(), forKey: Key.visibleOutputs.of(profile))
    }

    /// Output pairs in the menu bar panel; every one with a volume at first.
    func menuBarOutputs(for profile: DeviceProfile) -> Set<String> {
        let possible = Set(profile.physicalOutputs.filter { profile.hasGainStage(wValue: $0.wValue) }.map(\.pairLabel))
        return defaults.stringArray(forKey: Key.menuBarOutputs.of(profile)).map(possible.intersection) ?? possible
    }
    func save(menuBarOutputs: Set<String>, for profile: DeviceProfile) {
        defaults.set(menuBarOutputs.sorted(), forKey: Key.menuBarOutputs.of(profile))
    }
}
