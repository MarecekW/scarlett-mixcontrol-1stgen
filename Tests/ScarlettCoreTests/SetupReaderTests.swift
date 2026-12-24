import XCTest
@testable import ScarlettCore
import ScarlettTestSupport

final class SetupReaderTests: XCTestCase {
    private let profile = DeviceProfile.scarlett18i20

    /// An interface that already holds this setup.
    private func device(_ profile: DeviceProfile, holding setup: MixerSetup, reads: FakeTransport.Reads = .real)
        -> (ScarlettDevice, FakeTransport) {
        let usb = FakeTransport(reads: reads)
        let device = ScarlettDevice(profile: profile, transport: usb, writesAllowed: true)
        for (control, bytes) in setup.image(for: profile) { try? device.write(control, bytes) }
        return (device, usb)
    }

    private func write(_ device: ScarlettDevice, _ channel: Int, _ bus: Int, _ db: Double) {
        try? device.write(.gain(channel: channel, bus: bus), gainBytes(db: db))
    }

    func testAModelThatAnswersZerosIsNotTrusted() {
        for model in [DeviceProfile.scarlett8i6, .scarlett18i8] {
            let (device, _) = device(model, holding: .standard(for: model), reads: .zeroLevelsAndRouting)
            XCTAssertNil(device.readMixer(), model.modelName)
        }
    }

    func testAFactoryFresh18i20IsTrusted() throws {
        // Every cell at 0 dB: only the routing shows that the reads are real.
        let flat = { () -> MixerSetup in
            var setup = MixerSetup.standard(for: self.profile)
            setup.unlink(channel: 16)
            for ch in [16, 17] { for bus in setup.mixes.indices { setup[ch, bus].pan = 0 } }
            return setup
        }()
        let (device, usb) = device(profile, holding: flat)
        let reading = try XCTUnwrap(device.readMixer())
        XCTAssertEqual(MixerSetup(reading: reading, profile: profile), flat)
        usb.fail { $0.index == 0x3300 }
        XCTAssertNil(device.readMixer())
    }

    func testAFailedLevelReadIsNotTrusted() {
        let (device, usb) = device(profile, holding: .standard(for: profile))
        XCTAssertNotNil(device.readMixer())
        usb.fail { $0 == .init(index: 0x3c00, value: 0x0100) }
        XCTAssertNil(device.readMixer())
    }

    func testReadingGivesTheSameBytesAndFindsLinks() throws {
        var setup = MixerSetup.standard(for: profile)
        setup[0, 0] = .init(level: -12, pan: 0.5)
        setup[3, 2].isMuted = true
        setup[16, 4].level = MixGain.floorDb
        let (device, _) = device(profile, holding: setup)
        let read = MixerSetup(reading: try XCTUnwrap(device.readMixer()), profile: profile)
        XCTAssertTrue(read.isLinked(16))
        XCTAssertEqual(read.image(for: profile), setup.image(for: profile))
    }

    private func loaded(_ setup: MixerSetup, change: (ScarlettDevice) -> Void) throws -> MixerSetup {
        let (device, _) = device(profile, holding: setup)
        let sent = setup.image(for: profile)
        change(device)
        let reading = try XCTUnwrap(device.readMixer())
        var result = setup
        _ = result.update(from: reading, lastSent: sent, profile: profile)
        // Whatever the settings became, they send what the interface holds.
        for (control, bytes) in result.image(for: profile) {
            guard let read = reading.image[control] else { continue }
            if case .gain = control {
                XCTAssertEqual(levelDb(bytes), levelDb(read), accuracy: 0.01, "\(control)")
            } else {
                XCTAssertEqual(bytes, read, "\(control)")
            }
        }
        return result
    }

    func testLoadingAnUnchangedInterfaceKeepsEverySetting() throws {
        var setup = MixerSetup.standard(for: profile)
        setup[0, 0] = .init(level: -5, isMuted: true)
        setup[1, 2].isSoloed = true
        setup[16, 0].width = 0.3
        setup.splitMix(pair: 3)
        XCTAssertEqual(try loaded(setup) { _ in }, setup)
    }

    func testLoadingTakesOverOnlyWhatChanged() throws {
        var setup = MixerSetup.standard(for: profile)
        setup[0, 0] = .init(level: -5, isMuted: true)
        let result = try loaded(setup) {
            self.write($0, 1, 0, -20)
            self.write($0, 1, 1, -20)
            try? $0.setMixerSource(channel: 2, source: .adat1)
        }
        XCTAssertEqual(result[0, 0], setup[0, 0])
        XCTAssertEqual(result[1, 0], .init(level: -20))
        XCTAssertEqual(result.channels[2].source, .adat1)
    }

    func testLoadingAChangeInASoloedMixSoundsAsRead() throws {
        var setup = MixerSetup.standard(for: profile)
        setup[1, 0] = .init(level: -3, isSoloed: true)
        setup[4, 0].level = -9
        let result = try loaded(setup) { self.write($0, 2, 0, -30) }
        XCTAssertFalse(result.hasSolo(inMix: 0))
        XCTAssertEqual(result[4, 0], .init(level: -9, isMuted: true))
        XCTAssertEqual(result[1, 0].level, -3)
    }

    func testLoadingAChangedPairSplitsIt() throws {
        let setup = MixerSetup.standard(for: profile)
        let result = try loaded(setup) { self.write($0, 17, 0, -10) }
        XCTAssertFalse(result.isLinked(16))
        XCTAssertEqual(result[16, 0].pan, -1)
    }

    func testLoadingAPairMovedTogetherKeepsItLinked() throws {
        let result = try loaded(.standard(for: profile)) {
            for bus in 0..<8 { self.write($0, 16 + bus % 2, bus, -10) }
        }
        XCTAssertTrue(result.isLinked(16))
        XCTAssertEqual(result[16, 0], .init(level: -10))
    }

    func testASourceOnTwoChannelsIsTakenOnce() throws {
        let (device, _) = device(profile, holding: .standard(for: profile))
        try device.setMixerSource(channel: 9, source: .daw1)
        let reading = try XCTUnwrap(device.readMixer())
        XCTAssertTrue(MixerSetup(reading: reading, profile: profile).isValid(for: profile))
        var setup = MixerSetup.standard(for: profile)
        _ = setup.update(from: reading, lastSent: setup.image(for: profile), profile: profile)
        XCTAssertTrue(setup.isValid(for: profile))
    }

    func testLoadingKeepsTenthsEvenFromAnInterfaceThatRoundsThem() throws {
        var setup = MixerSetup.standard(for: profile)
        setup[0, 0].level = -3.4
        setup[1, 0].isSoloed = true
        setup[16, 0] = .init(level: -9.3, width: 0.5)
        XCTAssertEqual(try loaded(setup) { _ in }, setup)

        let (device, _) = device(profile, holding: setup)
        let sent = setup.image(for: profile)
        for case (.gain(let channel, let bus), let bytes) in sent { write(device, channel, bus, levelDb(bytes).rounded()) }
        var result = setup
        XCTAssertEqual(result.update(from: try XCTUnwrap(device.readMixer()), lastSent: sent, profile: profile), [])
        XCTAssertEqual(result, setup)
    }
}
