import Foundation
import ScarlettCore

/// A named mixer setup: in the app's preset list, or a `.scmx` snapshot file.
struct ScarlettPreset: Codable, Identifiable, Hashable {
    static let currentVersion = 3

    let id: UUID
    var name: String
    var createdAt: Date
    var version = Self.currentVersion
    var setup: MixerSetup

    init(id: UUID = UUID(), name: String, createdAt: Date = Date(), setup: MixerSetup) {
        self.id = id
        self.name = name
        self.createdAt = createdAt
        self.setup = setup
    }

    static func == (a: Self, b: Self) -> Bool { a.id == b.id && a.name == b.name && a.setup == b.setup }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }

    /// A typed preset name as stored: surrounding spaces trimmed.  Empty
    /// means "no name".
    static func normalizedName(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespaces)
    }

    /// The model it was made on, e.g. "Scarlett 18i8 (1st Gen)".
    var deviceName: String {
        DeviceProfile.forProductID(setup.productID)?.displayName
            ?? String(format: "Unknown device (0x%04x)", setup.productID)
    }

    /// Read a snapshot file of any version.
    static func decode(_ data: Data) throws -> ScarlettPreset {
        struct Version: Decodable { var version: Int? }
        let version = try JSONDecoder().decode(Version.self, from: data).version
        if let version, version > currentVersion {
            throw ScarlettPresetError.invalid("it was made with a newer version of this app")
        }
        guard version == nil else { return try JSONDecoder().decode(Self.self, from: data) }
        return try JSONDecoder().decode(LegacyPreset.self, from: data).converted()
    }

    /// Throws unless the setup is for this model and complete.
    func validate(for profile: DeviceProfile) throws {
        guard setup.productID == profile.productID else {
            throw ScarlettPresetError.deviceMismatch(preset: deviceName, connected: profile.displayName)
        }
        guard setup.isValid(for: profile) else {
            throw ScarlettPresetError.invalid("its contents don't fit the \(profile.modelName)")
        }
    }
}

/// What the user last loaded, and the setup right after loading it, to tell
/// whether it was changed since.
struct LoadedPreset: Codable, Equatable {
    enum Source: Codable, Equatable {
        /// A saved preset, by id so a rename keeps the link.
        case preset(UUID)
        /// A snapshot file, by file name.
        case file(String)
        case factoryDefault
    }
    var source: Source
    var baseline: MixerSetup
}

enum ScarlettPresetError: LocalizedError {
    case notConnected
    case nothingToSave
    case unknownLegacyDevice
    case deviceMismatch(preset: String, connected: String)
    case invalid(String)

    var errorDescription: String? {
        switch self {
        case .notConnected:
            return "No Scarlett is connected."
        case .nothingToSave:
            return "The mixer isn't set up yet, so there is nothing to save."
        case .unknownLegacyDevice:
            return "This old preset doesn't say which Scarlett it was made on."
        case .deviceMismatch(let preset, let connected):
            return "This preset is for the \(preset), but the \(connected) is connected. Presets can't be used on another model because its outputs differ."
        case .invalid(let reason):
            return "This preset can't be loaded: \(reason)."
        }
    }
}

// MARK: - Up to 0.3.0-beta.1

/// A preset or snapshot file from versions up to 0.3.0-beta.1.
struct LegacyPreset: Decodable {
    var id: UUID
    var name: String
    var createdAt: Date
    var productID: UInt16?
    var routes: [UInt16: UInt8]
    var mixerSources: [UInt8]
    var mixerLevels: [[Double]]
    var mixerPans: [[Double]]
    var mixerMutes: [Bool]
    var mixerSolos: [Bool]
    var mixerNames: [String]
    var linkedLefts: [Int]

    /// The first versions didn't store the model.  Only the 8i6 (3 mix pairs)
    /// and the 18i8 (4) could make presets then.
    private var profile: DeviceProfile? {
        if let productID { return .forProductID(productID) }
        return [DeviceProfile.scarlett8i6, .scarlett18i8].first { $0.stereoPairCount == mixerLevels.first?.count }
    }

    func converted() throws -> ScarlettPreset {
        guard let profile else { throw ScarlettPresetError.unknownLegacyDevice }
        let mixer = LegacyMixer(levels: mixerLevels, pans: mixerPans, mutes: mixerMutes, solos: mixerSolos,
                                sources: mixerSources, names: mixerNames, linkedLefts: linkedLefts, routes: routes)
        guard let converted = mixer.converted(for: profile) else {
            throw ScarlettPresetError.invalid("it is incomplete")
        }
        return ScarlettPreset(id: id, name: name, createdAt: createdAt, setup: converted.setup)
    }
}
