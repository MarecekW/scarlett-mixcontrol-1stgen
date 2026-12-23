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
}
