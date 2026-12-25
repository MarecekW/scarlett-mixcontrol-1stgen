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
        case shownChannels = "scarlett.shownChannels.v1"
        case pinnedChannels = "scarlett.pinnedChannels.v1"
        case setupQuestionAnswered = "scarlett.setupQuestionAnswered.v3"
        // Unchanged since earlier versions.
        case selectedMix = "scarlett.selectedBus.v2"
        case visibleOutputs = "scarlett.visibleOutputs.v1"
        case menuBarOutputs = "scarlett.menuBarOutputs.v1"
        case volumeKeyOutput = "scarlett.volumeKeyOutput.v1"

        func of(_ profile: DeviceProfile) -> String { "\(rawValue).\(profile.productID)" }
    }

    private func read<T: Decodable>(_ type: T.Type, _ key: String) -> T? {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(type, from: $0) }
    }

    /// The value under a current key.  Data from older versions counts only
    /// while there's nothing under it: going back to that later would undo
    /// everything since.  What can't be used is kept aside, because the next
    /// save replaces it.
    private func read<T: Decodable>(_ type: T.Type, _ key: String, orOld old: () -> T?,
                                    isUsable: (T) -> Bool = { _ in true }) -> T? {
        guard defaults.object(forKey: key) != nil else { return old() }
        if let value = read(type, key), isUsable(value) { return value }
        keepCopy(key)
        return nil
    }

    private func keepCopy(_ key: String) {
        defaults.set(defaults.object(forKey: key), forKey: key + ".unreadable")
    }

    private func write(_ value: some Encodable, _ key: String) {
        if let data = try? JSONEncoder().encode(value) { defaults.set(data, forKey: key) }
    }

    // MARK: - Setup

    /// The saved setup, and the pairs that had to be unlinked to convert it.
    func setup(for profile: DeviceProfile) -> (setup: MixerSetup, unlinked: [Int])? {
        var unlinked: [Int] = []
        let setup = read(MixerSetup.self, Key.setup.of(profile), orOld: {
            let old = legacySetup(for: profile)
            unlinked = old?.unlinked ?? []
            return old?.setup
        }, isUsable: { $0.isValid(for: profile) })
        return setup.map { ($0, unlinked) }
    }

    /// There is a saved setup, but `setup(for:)` can't use it.
    func setupIsUnreadable(for profile: DeviceProfile) -> Bool {
        hasSetup(for: profile) && setup(for: profile) == nil
    }

    /// Something was saved by this version already.
    func hasSetup(for profile: DeviceProfile) -> Bool { defaults.object(forKey: Key.setup.of(profile)) != nil }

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
        let inputs = read([Int: MixBus].self, Key.usbInputs.of(profile), orOld: {
            read([UInt16: UInt8].self, "scarlett.captureRoutes.v2.\(profile.productID)").map { old in
                Dictionary(uniqueKeysWithValues: old.compactMap { input, source in
                    MixBus(rawValue: source).map { (Int(input), $0) }
                })
            }
        })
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
        init(value: Value?) { self.value = value }
        init(from decoder: Decoder) throws { value = try? Value(from: decoder) }
    }

    /// And how many can't be read.
    func presets() -> (readable: [ScarlettPreset], skipped: Int) {
        let key = Key.presets.rawValue
        guard let presets = read([Readable<ScarlettPreset>].self, key, orOld: {
            read([Readable<LegacyPreset>].self, "scarlett.presets.v1")?.map { .init(value: try? $0.value?.converted()) }
        }) else { return ([], 0) }
        let readable = presets.compactMap(\.value)
        let skipped = presets.count - readable.count
        if skipped > 0, defaults.object(forKey: key) != nil { keepCopy(key) }
        return (readable, skipped)
    }

    func save(_ presets: [ScarlettPreset]) { write(presets, Key.presets.rawValue) }

    func loadedPreset(for profile: DeviceProfile) -> LoadedPreset? {
        read(LoadedPreset?.self, Key.loadedPreset.of(profile), orOld: { legacyLoadedPreset(for: profile) }) ?? nil
    }

    /// nil is saved too, so that the old version's doesn't come back.
    func save(_ loaded: LoadedPreset?, for profile: DeviceProfile) {
        write(loaded, Key.loadedPreset.of(profile))
    }

    private func legacyLoadedPreset(for profile: DeviceProfile) -> LoadedPreset? {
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

    // MARK: - Choices

    var frontPanelControlsMonitor: Bool {
        defaults.object(forKey: "scarlett.frontPanelControlsMonitor.v1") as? Bool ?? true
    }
    func save(frontPanelControlsMonitor: Bool) {
        defaults.set(frontPanelControlsMonitor, forKey: "scarlett.frontPanelControlsMonitor.v1")
    }

    var volumeKeysEnabled: Bool { defaults.bool(forKey: "scarlett.volumeKeys.v1") }
    func save(volumeKeysEnabled: Bool) { defaults.set(volumeKeysEnabled, forKey: "scarlett.volumeKeys.v1") }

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

    func shownChannels(for profile: DeviceProfile) -> [Int: Bool] {
        read([Int: Bool].self, Key.shownChannels.of(profile)) ?? [:]
    }
    func save(shownChannels: [Int: Bool], for profile: DeviceProfile) {
        write(shownChannels, Key.shownChannels.of(profile))
    }

    func pinnedChannels(for profile: DeviceProfile) -> Set<Int> {
        read(Set<Int>.self, Key.pinnedChannels.of(profile)) ?? []
    }
    func save(pinnedChannels: Set<Int>, for profile: DeviceProfile) {
        write(pinnedChannels, Key.pinnedChannels.of(profile))
    }

    private func pairsWithVolume(of profile: DeviceProfile) -> [String] {
        profile.physicalOutputs.filter { profile.hasGainStage(wValue: $0.wValue) }.map(\.pairLabel)
    }

    /// Output pairs in the menu bar panel; every one with a volume at first.
    func menuBarOutputs(for profile: DeviceProfile) -> Set<String> {
        let possible = Set(pairsWithVolume(of: profile))
        return defaults.stringArray(forKey: Key.menuBarOutputs.of(profile)).map(possible.intersection) ?? possible
    }
    func save(menuBarOutputs: Set<String>, for profile: DeviceProfile) {
        defaults.set(menuBarOutputs.sorted(), forKey: Key.menuBarOutputs.of(profile))
    }

    /// The output pair the Mac's volume keys work on; Monitor at first.
    func volumeKeyOutput(for profile: DeviceProfile) -> String {
        let possible = pairsWithVolume(of: profile)
        let saved = defaults.object(forKey: Key.volumeKeyOutput.of(profile)) as? String
        return saved.flatMap { possible.contains($0) ? $0 : nil } ?? possible.first ?? ""
    }
    func save(volumeKeyOutput: String, for profile: DeviceProfile) {
        defaults.set(volumeKeyOutput, forKey: Key.volumeKeyOutput.of(profile))
    }
}
