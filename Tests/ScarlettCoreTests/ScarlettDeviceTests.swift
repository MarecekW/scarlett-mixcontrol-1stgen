import XCTest
import ScarlettCore
import ScarlettTestSupport

final class ScarlettDeviceTests: XCTestCase {
    func testWritesReachTheInterface() throws {
        let usb = FakeTransport(reads: .real)
        let dev = ScarlettDevice(profile: .scarlett18i8, transport: usb, writesAllowed: true)
        try dev.setMixerGain(channel: 2, bus: .m3, db: -6)
        XCTAssertEqual(usb.writes.count, 1)
        XCTAssertEqual(try dev.getMixerGain(channel: 2, bus: .m3), -6)
    }

    func testAReadOnlyDeviceNeverWrites() throws {
        let usb = FakeTransport(reads: .real)
        let dev = ScarlettDevice(profile: .scarlett18i8, transport: usb, writesAllowed: false)
        XCTAssertThrowsError(try dev.setMixerGain(channel: 0, bus: .m1, db: 0))
        XCTAssertThrowsError(try dev.setRouteSource(wValue: 0, from: .m1))
        XCTAssertThrowsError(try dev.setSampleRate(44_100))
        XCTAssertThrowsError(try dev.saveSettingsToHardware())
        XCTAssertTrue(usb.writes.isEmpty)
        XCTAssertNoThrow(try dev.getClockSource())
    }

    func testZeroReadsHideWhatTheInterfaceHolds() throws {
        let usb = FakeTransport(reads: .zeroLevelsAndRouting)
        let dev = ScarlettDevice(profile: .scarlett18i8, transport: usb, writesAllowed: true)
        try dev.setMixerGain(channel: 0, bus: .m1, db: -40)
        try dev.setMixerSource(channel: 0, source: .daw1)
        XCTAssertEqual(try dev.getMixerGain(channel: 0, bus: .m1), 0)
        XCTAssertEqual(try dev.getMixerSource(channel: 0), .daw1)
    }

    func testOnlyThe18i20IsAskedForItsFrontPanel() {
        for profile in DeviceProfile.all {
            let dev = ScarlettDevice(profile: profile, transport: FakeTransport(reads: .real), writesAllowed: false)
            if profile == .scarlett18i20 {
                XCTAssertNoThrow(try dev.getHardwareMonitorControls())
            } else {
                XCTAssertThrowsError(try dev.getHardwareMonitorControls()) { XCTAssertTrue($0 is ScarlettError) }
            }
        }
    }

    private let standalone = FakeTransport.Address(index: 0x3c00, value: 0x00f0)

    func testStandaloneSettingIsTurnedOnOnlyWhenOff() throws {
        let usb = FakeTransport(reads: .real)
        let dev = ScarlettDevice(profile: .scarlett18i20, transport: usb, writesAllowed: true)
        let get = FakeTransport.Request.get(cmd: 0x03, standalone, length: 1)
        let set = FakeTransport.Request.set(cmd: 0x03, standalone, [0x01])

        XCTAssertEqual(dev.turnOnStandaloneSetting()?.description, "Standalone setting was off, now turned on")
        XCTAssertEqual(usb.requests, [get, set, get])
        XCTAssertEqual(dev.turnOnStandaloneSetting()?.description, "Standalone setting was already on")
        XCTAssertEqual(usb.requests, [get, set, get, get])
    }

    func testAStandaloneSettingThatStaysOffIsNotCalledOn() {
        final class Deaf: ControlTransport {
            func controlOut(cmd: UInt8, value: UInt16, index: UInt16, data: [UInt8]) {}
            func controlIn(cmd: UInt8, value: UInt16, index: UInt16, length: UInt16) -> [UInt8] {
                [UInt8](repeating: 0, count: Int(length))
            }
            func firmwareBCD() -> UInt16? { nil }
            func serialNumber() -> String? { nil }
        }
        let dev = ScarlettDevice(profile: .scarlett18i20, transport: Deaf(), writesAllowed: true)
        guard case .stayedOff = dev.turnOnStandaloneSetting() else { return XCTFail() }
    }

    func testStandaloneSettingIsNotWrittenWhenItCannotBeRead() throws {
        let usb = FakeTransport(reads: .real)
        let dev = ScarlettDevice(profile: .scarlett18i20, transport: usb, writesAllowed: true)
        usb.fail { _ in true }
        guard case .notRead = dev.turnOnStandaloneSetting() else { return XCTFail() }
        XCTAssertEqual(usb.requests, [.get(cmd: 0x03, standalone, length: 1)])
    }

    func testAReadOnlyDeviceKeepsItsStandaloneSetting() {
        let usb = FakeTransport(reads: .real)
        let dev = ScarlettDevice(profile: .scarlett18i20, transport: usb, writesAllowed: false)
        guard case .notTurnedOn = dev.turnOnStandaloneSetting() else { return XCTFail() }
        XCTAssertTrue(usb.writes.isEmpty)
    }

    func testOnlyThe18i20IsAskedForItsStandaloneSetting() {
        for profile in DeviceProfile.all where profile != .scarlett18i20 {
            let usb = FakeTransport(reads: .real)
            XCTAssertNil(ScarlettDevice(profile: profile, transport: usb, writesAllowed: true).turnOnStandaloneSetting())
            XCTAssertTrue(usb.requests.isEmpty, profile.modelName)
        }
    }

    func testLevelsKeepTheirTenths() {
        for db in [6, 0.5, 0, -0.1, -9.5, -40.3, -127.9] { XCTAssertEqual(levelDb(gainBytes(db: db)), db, accuracy: 0.002) }
        XCTAssertEqual(gainBytes(db: -9.5), [0x80, 0xF6])
        XCTAssertEqual([gainBytes(db: -128), gainBytes(db: -.infinity)], [[0, 0x80], [0, 0x80]])
        XCTAssertEqual([gainBytes(db: 9), attenuationBytes(db: 3)], [[0, 6], [0, 0]])
    }

    func testNewestFirmware() {
        XCTAssertEqual(DeviceProfile.all.filter { $0.latestFirmware == 608 }.map(\.modelName).sorted(), ["Scarlett 18i6", "Scarlett 8i6"])
    }
}
