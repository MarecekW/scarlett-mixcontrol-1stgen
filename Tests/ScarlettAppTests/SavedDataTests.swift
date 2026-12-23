import XCTest
import ScarlettCore
import ScarlettTestSupport
@testable import ScarlettApp

@MainActor
final class SavedDataTests: XCTestCase {
    /// What 0.3.0-beta.1 stored for an 18i8.
    private func addOldData(to defaults: UserDefaults) throws {
        func put(_ value: some Encodable, _ key: String) throws {
            defaults.set(try JSONEncoder().encode(value), forKey: key)
        }
        struct Matrix: Encodable {
            var levels = Array(repeating: Array(repeating: 0.0, count: 4), count: 18)
            var pans = Array(repeating: Array(repeating: 0.0, count: 4), count: 18)
            var mutes = Array(repeating: false, count: 18)
            var solos = Array(repeating: false, count: 18)
            var sources = Array(repeating: SignalSource.off.rawValue, count: 18)
            var names = Array(repeating: "", count: 18)
            var linkedLefts = [4]
        }
        var matrix = Matrix()
        matrix.sources[4] = SignalSource.analog5.rawValue
        matrix.sources[5] = SignalSource.analog6.rawValue
        matrix.pans[4] = [-1, -1, -1, -1]
        matrix.pans[5] = [1, 1, 1, 1]
        matrix.levels[4][1] = 6
        matrix.levels[5][1] = 6
        matrix.mutes[4] = true
        matrix.mutes[5] = true
        matrix.names[4] = "Synth"
        let pid = DeviceProfile.scarlett18i8.productID
        let routes: [UInt16: UInt8] = [0: MixBus.m1.rawValue, 1: MixBus.m2.rawValue]
        try put(matrix, "scarlett.matrix.v2.\(pid)")
        try put(routes, "scarlett.routes.v2.\(pid)")
        try put([UInt16(0): MixBus.analog1.rawValue], "scarlett.captureRoutes.v2.\(pid)")

        struct Preset: Encodable {
            var id = UUID(), name = "Old", createdAt = Date(), productID = DeviceProfile.scarlett18i8.productID
            var routes: [UInt16: UInt8], mixerSources: [UInt8], mixerLevels: [[Double]], mixerPans: [[Double]]
            var mixerMutes: [Bool], mixerSolos: [Bool], mixerNames: [String], linkedLefts: [Int]
        }
        try put([Preset(routes: routes, mixerSources: matrix.sources, mixerLevels: matrix.levels,
                        mixerPans: matrix.pans, mixerMutes: matrix.mutes, mixerSolos: matrix.solos,
                        mixerNames: matrix.names, linkedLefts: matrix.linkedLefts)], "scarlett.presets.v1")
    }

    func testOldDataLoadsAndStaysAsItWas() throws {
        let rig = TestRig(.scarlett18i8, reads: .zeroLevelsAndRouting)
        try addOldData(to: rig.defaults)
        let before = rig.defaults.dictionaryRepresentation().filter { $0.key.hasPrefix("scarlett.") } as NSDictionary
        rig.relaunch()
        let setup = try XCTUnwrap(rig.state.setup)
        XCTAssertFalse(rig.state.showFirstLaunchPrompt)
        XCTAssertTrue(setup.isLinked(4))
        XCTAssertEqual(setup[4, 2], .init(level: 6, isMuted: true))
        XCTAssertEqual(setup.channels[4].name, "Synth")
        XCTAssertEqual(setup.outputs, [0: .m1, 1: .m2])
        XCTAssertEqual(rig.state.usbInputs, [0: .analog1])
        rig.assertHolds(setup)

        let preset = try XCTUnwrap(rig.state.presets.first)
        XCTAssertEqual(preset.setup, setup)
        try rig.state.userLoadPreset(preset)
        rig.state.userSavePreset(name: "New")
        rig.relaunch()
        XCTAssertEqual(rig.state.presets.map(\.name), ["Old", "New"])
        XCTAssertEqual(rig.state.setup, setup)
        for (key, value) in before {
            XCTAssertEqual(rig.defaults.object(forKey: key as! String) as? NSObject, value as? NSObject)
        }
    }

    func testASnapshotFileComesBackTheSame() throws {
        let rig = TestRig(.scarlett18i8, reads: .zeroLevelsAndRouting)
        rig.connect()
        rig.state.userLoadStandardSetup()
        rig.state.edit { $0[0, 0].level = -3; $0.channels[0].name = "Vocal"; $0.splitMix(pair: 1) }
        let setup = rig.state.setup
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).scmx")
        defer { try? FileManager.default.removeItem(at: file) }
        try rig.state.userExportSnapshot(to: file)
        rig.state.userLoadStandardSetup()
        try rig.state.userImportSnapshot(from: file)
        XCTAssertEqual(rig.state.setup, setup)
        XCTAssertFalse(rig.state.loadedPresetModified)
        rig.state.edit { $0[0, 0].level = 0 }
        XCTAssertTrue(rig.state.loadedPresetModified)

        let other = TestRig(.scarlett18i20, reads: .real)
        other.connect()
        XCTAssertThrowsError(try other.state.userImportSnapshot(from: file))
    }

    func testAPresetThatCannotBeReadDoesNotTakeTheOthersWithIt() throws {
        let rig = TestRig(.scarlett18i8, reads: .zeroLevelsAndRouting)
        let good = ScarlettPreset(name: "Good", setup: .standard(for: .scarlett18i8))
        let data = try JSONEncoder().encode(good)
        rig.defaults.set(Data("[{\"name\":\"Broken\"},".utf8) + data + Data("]".utf8), forKey: "scarlett.presets.v3")
        let saved = SetupStore(defaults: rig.defaults).presets()
        XCTAssertEqual(saved.readable, [good])
        XCTAssertEqual(saved.skipped, 1)
    }

    func testAnUnusableSetupNeverBringsTheOldOneBack() throws {
        let rig = TestRig(.scarlett18i8, reads: .zeroLevelsAndRouting)
        try addOldData(to: rig.defaults)
        let key = "scarlett.setup.v3.\(DeviceProfile.scarlett18i8.productID)"
        rig.defaults.set(Data("{}".utf8), forKey: key)
        rig.relaunch()
        XCTAssertNil(rig.state.setup)
        XCTAssertTrue(rig.usb.writes.isEmpty)
        rig.state.userLoadStandardSetup()
        rig.state.finishSending()
        XCTAssertEqual(rig.defaults.data(forKey: key + ".unreadable"), Data("{}".utf8))
    }

    func testAClearedLoadedPresetStaysCleared() throws {
        let rig = TestRig(.scarlett18i8, reads: .zeroLevelsAndRouting)
        let profile = DeviceProfile.scarlett18i8
        struct Old: Encodable {
            struct Content: Encodable {
                var routes: [UInt16: UInt8] = [:], mixerSources = Array(repeating: SignalSource.off.rawValue, count: 18)
                var mixerLevels = Array(repeating: Array(repeating: 0.0, count: 4), count: 18)
                var mixerPans = Array(repeating: Array(repeating: 0.0, count: 4), count: 18)
                var mixerMutes = Array(repeating: false, count: 18), mixerSolos = Array(repeating: false, count: 18)
                var mixerNames = Array(repeating: "", count: 18), linkedLefts: [Int] = []
            }
            var source = LoadedPreset.Source.file("old.scmx"), baseline = Content()
        }
        rig.defaults.set(try JSONEncoder().encode(Old()), forKey: "scarlett.loadedPreset.v1.\(profile.productID)")
        let store = SetupStore(defaults: rig.defaults)
        XCTAssertEqual(store.loadedPreset(for: profile)?.source, .file("old.scmx"))
        store.save(nil, for: profile)
        XCTAssertNil(store.loadedPreset(for: profile))
    }

    func testAPresetWithoutAnOutputKeepsItsRouting() throws {
        let rig = TestRig(.scarlett18i8, reads: .zeroLevelsAndRouting)
        rig.connect()
        rig.state.userLoadStandardSetup()
        var setup = MixerSetup.standard(for: .scarlett18i8)
        setup.outputs[0] = nil
        try rig.state.userLoadPreset(.init(name: "Partial", setup: setup))
        XCTAssertEqual(rig.state.setup?.outputs[0], .m1)
    }
}
