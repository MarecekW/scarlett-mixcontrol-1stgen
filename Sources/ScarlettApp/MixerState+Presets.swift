import Foundation
import ScarlettCore

extension MixerState {
    // MARK: - Loading

    func userLoadPreset(_ preset: ScarlettPreset) throws {
        try load(preset, as: .preset(preset.id))
    }

    func userImportSnapshot(from url: URL) throws {
        try load(.decode(Data(contentsOf: url)), as: .file(url.lastPathComponent))
        logEvent(.info, "Presets", "Loaded \(url.lastPathComponent)")
    }

    private func load(_ preset: ScarlettPreset, as source: LoadedPreset.Source) throws {
        guard isConnected else { throw ScarlettPresetError.notConnected }
        try preset.validate(for: profile)
        asOneStep {
            replaceSetup(setup.map(preset.setup.filled) ?? preset.setup)
            markLoaded(source)
        }
    }

    // MARK: - Saving

    /// Save the setup under a name, replacing this model's preset of that name.
    func userSavePreset(name: String) {
        let name = ScarlettPreset.normalizedName(name)
        guard let setup, !name.isEmpty else { return }
        let preset = ScarlettPreset(name: name, setup: setup)
        if let index = presetIndex(named: name, productID: setup.productID) {
            presets[index] = preset
        } else {
            presets.append(preset)
        }
        store.save(presets)
        markLoaded(.preset(preset.id))
    }

    /// Put the current setup in a saved preset, keeping its name and place.
    func userUpdatePreset(_ preset: ScarlettPreset) {
        guard let setup, let index = presets.firstIndex(where: { $0.id == preset.id }) else { return }
        presets[index].setup = setup
        store.save(presets)
        markLoaded(.preset(preset.id))
        logEvent(.info, "Presets", "Updated preset \(preset.name)")
    }

    func userExportSnapshot(to url: URL) throws {
        guard let setup else { throw ScarlettPresetError.nothingToSave }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let name = url.deletingPathExtension().lastPathComponent
        try encoder.encode(ScarlettPreset(name: name, setup: setup)).write(to: url)
        logEvent(.info, "Presets", "Saved \(url.lastPathComponent)")
    }

    func userDeletePreset(_ preset: ScarlettPreset) {
        presets.removeAll { $0.id == preset.id }
        store.save(presets)
        if loadedPreset?.source == .preset(preset.id) { setLoadedPreset(nil) }
    }

    // MARK: - Names

    /// True when a preset of the same model, or another one than this, has
    /// this name.
    func presetNameTaken(_ name: String, excluding preset: ScarlettPreset? = nil) -> Bool {
        presetIndex(named: ScarlettPreset.normalizedName(name), productID: preset?.setup.productID ?? profile.productID,
                    excluding: preset?.id) != nil
    }

    /// False, changing nothing, if the name is empty or taken.
    @discardableResult
    func userRenamePreset(_ preset: ScarlettPreset, to name: String) -> Bool {
        let name = ScarlettPreset.normalizedName(name)
        guard !name.isEmpty, !presetNameTaken(name, excluding: preset),
              let index = presets.firstIndex(where: { $0.id == preset.id }) else { return false }
        presets[index].name = name
        store.save(presets)
        return true
    }

    private func presetIndex(named name: String, productID: UInt16, excluding excluded: UUID? = nil) -> Int? {
        presets.firstIndex { $0.id != excluded && $0.name == name && $0.setup.productID == productID }
    }

    // MARK: - What's loaded

    static let standardSetupName = "Standard setup"

    var loadedPresetName: String? {
        switch loadedPreset?.source {
        case .preset(let id): return presets.first { $0.id == id }?.name
        case .file(let name): return name
        case .factoryDefault: return Self.standardSetupName
        case nil:             return nil
        }
    }

    /// Changed since it was loaded.
    var loadedPresetModified: Bool { loadedPreset.map { $0.baseline != setup } ?? false }

    func markLoaded(_ source: LoadedPreset.Source) {
        setLoadedPreset(setup.map { LoadedPreset(source: source, baseline: $0) })
    }

    func setLoadedPreset(_ loaded: LoadedPreset?) {
        loadedPreset = loaded
        store.save(loaded, for: profile)
    }
}
