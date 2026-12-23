import XCTest
@testable import ScarlettCore
import ScarlettTestSupport

final class DeviceSyncTests: XCTestCase {
    private let profile = DeviceProfile.scarlett18i8
    private let usb = FakeTransport(reads: .zeroLevelsAndRouting)

    private func makeSync(retryDelay: TimeInterval = 0.01, writesAllowed: Bool = true,
                          onFailure: @escaping @Sendable (Error) -> Void = { _ in }) -> DeviceSync {
        DeviceSync(device: ScarlettDevice(profile: profile, transport: usb, writesAllowed: writesAllowed),
                   retryDelay: retryDelay, onFailure: onFailure)
    }

    private func stored(_ control: DeviceControl) -> [UInt8] {
        usb.stored(index: control.address.index, value: control.address.value)
    }

    private func position(_ control: DeviceControl, _ bytes: [UInt8]? = nil) -> Int? {
        usb.writes.firstIndex {
            $0.address == .init(index: control.address.index, value: control.address.value)
                && (bytes == nil || $0.data == bytes!)
        }
    }

    private func assertHolds(_ image: DeviceImage, line: UInt = #line) {
        for (control, bytes) in image { XCTAssertEqual(stored(control), bytes, "\(control)", line: line) }
    }

    func testOnlyDifferencesAreSent() {
        let sync = makeSync()
        var setup = MixerSetup.standard(for: profile)
        sync.setAndResend(setup.image(for: profile))
        sync.waitUntilSent()
        assertHolds(setup.image(for: profile))
        usb.clearWrites()

        setup[0, 0].level = -10
        sync.set(setup.image(for: profile))
        sync.waitUntilSent()
        XCTAssertEqual(usb.writes.count, 2)
        assertHolds(setup.image(for: profile))
    }

    func testResendingCorrectsChangesFromOutside() {
        let sync = makeSync()
        let image = MixerSetup.standard(for: profile).image(for: profile)
        sync.setAndResend(image)
        sync.waitUntilSent()
        let level = DeviceControl.gain(channel: 0, bus: 0), source = DeviceControl.source(channel: 0)
        usb.preset(index: level.address.index, value: level.address.value, [0, 0x80])
        usb.preset(index: source.address.index, value: source.address.value, [0xff, 0])
        sync.setAndResend(image)
        sync.waitUntilSent()
        assertHolds(image)
    }

    func testAnUnknownChannelIsSilentWhileItsSourceChanges() {
        let sync = makeSync()
        sync.setAndResend(MixerSetup.standard(for: profile).image(for: profile))
        sync.waitUntilSent()
        let level = DeviceControl.gain(channel: 0, bus: 0)
        let silenced = position(level, [0, 0x80])!, source = position(.source(channel: 0))!
        XCTAssertLessThan(silenced, source)
        XCTAssertLessThan(source, position(level, [0, 0])!)
    }

    func testMatchingSourcesAreNotInterrupted() {
        let setup = MixerSetup.standard(for: profile)
        let image = setup.image(for: profile)
        for (control, bytes) in image {
            usb.preset(index: control.address.index, value: control.address.value, bytes)
        }
        let sync = makeSync()
        sync.setAndResend(image)
        sync.waitUntilSent()
        for write in usb.writes { XCTAssertNotEqual(write.address.index, 0x3200) }
        XCTAssertNil(position(.gain(channel: 0, bus: 0), [0, 0x80]))
        // Levels are right before an output starts to play the mix.
        XCTAssertLessThan(position(.gain(channel: 17, bus: 1))!, position(.output(0))!)
    }

    func testLevelsGoDownBeforeAndUpAfterRoutingChanges() {
        let sync = makeSync()
        var setup = MixerSetup.standard(for: profile)
        setup[0, 0].level = -40
        sync.setAndResend(setup.image(for: profile))
        sync.waitUntilSent()
        usb.clearWrites()
        setup[0, 0].level = 0
        setup[1, 0].level = -40
        setup.setSource(.adat1, channel: 0)
        setup.outputs[0] = .daw1
        sync.set(setup.image(for: profile))
        sync.waitUntilSent()
        let down = position(.gain(channel: 1, bus: 0))!, up = position(.gain(channel: 0, bus: 0))!
        for middle in [position(.source(channel: 0))!, position(.output(0))!] {
            XCTAssertLessThan(down, middle)
            XCTAssertLessThan(middle, up)
        }
    }

    func testAMovedSourceIsNeverOnTwoChannels() {
        let sync = makeSync()
        var setup = MixerSetup.standard(for: profile)
        sync.setAndResend(setup.image(for: profile))
        sync.waitUntilSent()
        usb.clearWrites()
        setup.channels[0].source = .analog2
        setup.channels[1].source = .analog1
        sync.set(setup.image(for: profile))
        sync.waitUntilSent()
        var held: [UInt16: UInt8] = [0x0600: 0x08, 0x0601: 0x09]
        for write in usb.writes where write.address.index == 0x3200 {
            held[write.address.value] = write.data[0]
            let playing = held.values.filter { $0 != 0xff }
            XCTAssertEqual(playing.count, Set(playing).count)
        }
        assertHolds(setup.image(for: profile))
    }

    func testAFailedWriteIsSentAgain() {
        let sync = makeSync()
        usb.fail { $0.index == 0x3300 }
        let image = MixerSetup.standard(for: profile).image(for: profile)
        sync.setAndResend(image)
        sync.waitUntilSent()
        XCTAssertNil(sync.lastSent(.output(0)))
        usb.fail(nil)
        let done = expectation(description: "retried")
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.1) { done.fulfill() }
        wait(for: [done], timeout: 2)
        sync.waitUntilSent()
        assertHolds(image)
    }

    func testGivesUpAfterAFewRetriesAndReportsOnce() {
        let failed = expectation(description: "reported")
        let sync = makeSync { _ in failed.fulfill() }
        usb.fail { _ in true }
        sync.set([.output(0): [0, 0]])
        wait(for: [failed], timeout: 2)
        usb.fail(nil)
        sync.set([.output(1): [1, 0]])
        sync.waitUntilSent()
        assertHolds([.output(0): [0, 0], .output(1): [1, 0]])
    }

    func testAStoppedSyncSendsNothingMore() {
        let sync = makeSync()
        sync.stop()
        sync.set([.output(0): [0, 0]])
        sync.waitUntilSent()
        XCTAssertTrue(usb.writes.isEmpty)
    }

    func testBlockedWritesDoNotCountAsSent() {
        let sync = makeSync(writesAllowed: false)
        sync.set([.output(0): [0, 0]])
        sync.waitUntilSent()
        XCTAssertNil(sync.lastSent(.output(0)))
    }

    func testAnUnknownOutputIsNotSent() {
        var setup = MixerSetup.standard(for: profile)
        setup.outputs[2] = nil
        XCTAssertNil(setup.image(for: profile)[.output(2)])
        XCTAssertNotNil(setup.image(for: profile)[.output(3)])
    }
}
