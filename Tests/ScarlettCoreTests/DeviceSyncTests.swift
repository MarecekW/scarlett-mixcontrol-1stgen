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

    private func position(_ control: DeviceControl, _ bytes: [UInt8]? = nil) -> Int? {
        usb.writes.firstIndex {
            $0.address == .init(index: control.address.index, value: control.address.value)
                && (bytes == nil || $0.data == bytes!)
        }
    }

    private func assertHolds(_ image: DeviceImage, line: UInt = #line) {
        for (control, bytes) in image { XCTAssertEqual(usb.stored(control), bytes, "\(control)", line: line) }
    }

    private func waitFor(line: UInt = #line, _ condition: () -> Bool) {
        let end = Date() + 2
        while !condition(), Date() < end { usleep(2000) }
        XCTAssertTrue(condition(), line: line)
    }

    private final class Counter: @unchecked Sendable {
        private let lock = NSLock()
        private var value = 0
        var count: Int { lock.withLock { value } }
        func add() { lock.withLock { value += 1 } }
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
        usb.preset(level, [0, 0x80])
        usb.preset(source, [0xff, 0])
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
        usb.preset(image)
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
        setup.setStripSource(.adat1, channel: 0)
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
        XCTAssertNil(sync.lastSent[.output(0)])
        usb.fail(nil)
        waitFor { sync.lastSent == image }
        assertHolds(image)
    }

    func testAFailingControlIsReportedOnceAndRecovers() {
        let reports = Counter()
        let sync = makeSync { _ in reports.add() }
        usb.fail { _ in true }
        for level in 1...30 { sync.set([.outputLevel(0): attenuationBytes(db: Double(-level))]) }
        waitFor { reports.count == 1 }
        for level in 1...30 { sync.set([.outputLevel(0): attenuationBytes(db: Double(-level))]) }
        sync.waitUntilSent()
        XCTAssertEqual(reports.count, 1)
        usb.fail(nil)
        sync.set([.output(1): [1, 0]])
        sync.waitUntilSent()
        assertHolds([.outputLevel(0): attenuationBytes(db: -30), .output(1): [1, 0]])
    }

    func testAControlThatAlwaysFailsDoesNotHoldUpTheOthers() {
        let sync = makeSync()
        let broken = DeviceControl.gain(channel: 0, bus: 7)
        usb.fail { $0 == .init(index: broken.address.index, value: broken.address.value) }
        var image = MixerSetup.standard(for: profile).image(for: profile)
        sync.setAndResend(image)
        image[broken] = nil
        waitFor { image.allSatisfy { sync.lastSent[$0.key] == $0.value } }
        assertHolds(image)
    }

    func testAFailedWriteThatArrivedIsCorrected() {
        let sync = makeSync(retryDelay: 60)
        let level = DeviceControl.outputLevel(0)
        sync.set([level: attenuationBytes(db: -40)])
        sync.waitUntilSent()
        usb.fail(writesArrive: true) { _ in true }
        sync.set([level: attenuationBytes(db: 0)])
        sync.waitUntilSent()
        usb.fail(nil)
        sync.set([level: attenuationBytes(db: -40)])
        sync.waitUntilSent()
        assertHolds([level: attenuationBytes(db: -40)])
    }

    func testResendingRaisesLevelsLast() {
        let sync = makeSync()
        var setup = MixerSetup.standard(for: profile)
        setup[0, 2].level = -40
        setup.outputs[2] = .m3
        sync.setAndResend(setup.image(for: profile))
        sync.waitUntilSent()
        usb.clearWrites()
        setup[0, 2].level = 0
        setup.outputs[2] = .m1
        sync.setAndResend(setup.image(for: profile))
        sync.waitUntilSent()
        XCTAssertLessThan(position(.output(2))!, position(.gain(channel: 0, bus: 2), [0, 0])!)
    }

    func testResendingSilencesAChannelChangedFromOutside() {
        let sync = makeSync()
        var setup = MixerSetup.standard(for: profile)
        setup[0, 0].level = -40
        sync.setAndResend(setup.image(for: profile))
        sync.waitUntilSent()
        usb.preset(.source(channel: 0), [0, 0])
        usb.preset(.gain(channel: 0, bus: 0), gainBytes(db: 6))
        usb.clearWrites()
        sync.setAndResend(setup.image(for: profile))
        sync.waitUntilSent()
        XCTAssertLessThan(position(.gain(channel: 0, bus: 0), gainBytes(db: -128))!, position(.source(channel: 0))!)
        assertHolds(setup.image(for: profile))
    }

    func testAdoptingKeepsAChangeMadeMeanwhile() {
        let sync = makeSync()
        let level = DeviceControl.outputLevel(0), mute = DeviceControl.outputMute(0)
        sync.adopt { _ in
            sync.set([level: attenuationBytes(db: 0)])
            return [level: attenuationBytes(db: -20), mute: muteBytes(true)]
        }
        sync.waitUntilSent()
        assertHolds([level: attenuationBytes(db: 0)])
        XCTAssertNil(position(mute))
    }

    func testWorkThatNeedsEverythingSentDoesNotRunWithoutIt() async throws {
        let sync = makeSync(retryDelay: 60)
        let runs = Counter()
        usb.fail { $0.index == 0x3300 }
        sync.set([.output(0): [0, 0]])
        sync.waitUntilSent()
        do {
            try await sync.performWhenSent { _ in runs.add() }
            XCTFail("ran")
        } catch ScarlettError.changesNotSent {}
        XCTAssertEqual(runs.count, 0)
        // Doesn't wait for the retry.
        usb.fail(nil)
        try await sync.performWhenSent { _ in runs.add() }
        XCTAssertEqual(runs.count, 1)
        assertHolds([.output(0): [0, 0]])
        sync.stop()
        sync.perform { _ in runs.add() }
        sync.waitUntilSent()
        XCTAssertEqual(runs.count, 1)
    }

    func testAFailedOffKeepsTheSourceFromPlayingTwice() {
        let sync = makeSync()
        var setup = MixerSetup.standard(for: profile)
        sync.setAndResend(setup.image(for: profile))
        sync.waitUntilSent()
        usb.fail { $0 == .init(index: 0x3200, value: 0x0600) }
        setup.setStripSource(.analog1, channel: 9)
        setup.outputs[0] = .daw1
        sync.set(setup.image(for: profile))
        waitFor { sync.lastSent[.output(0)] == [0, 0] }
        XCTAssertEqual(usb.stored(.source(channel: 9)), [0xff, 0])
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
        XCTAssertNil(sync.lastSent[.output(0)])
    }

    func testAnUnknownOutputIsNotSent() {
        var setup = MixerSetup.standard(for: profile)
        setup.outputs[2] = nil
        XCTAssertNil(setup.image(for: profile)[.output(2)])
        XCTAssertNotNil(setup.image(for: profile)[.output(3)])
    }
}
