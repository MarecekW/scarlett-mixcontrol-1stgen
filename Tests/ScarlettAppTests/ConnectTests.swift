import XCTest
import ScarlettCore
import ScarlettTestSupport
@testable import ScarlettApp

@MainActor
final class ConnectTests: XCTestCase {
    func testEveryModelConnects() {
        for profile in DeviceProfile.supported {
            let rig = TestRig(profile, reads: .real)
            rig.connect()
            XCTAssertEqual(rig.state.connection, .connected, profile.displayName)
            XCTAssertEqual(rig.state.profile.productID, profile.productID)
        }
    }

    func testAReadOnlyBuildSendsNothing() {
        for profile in DeviceProfile.supported {
            let rig = TestRig(profile, reads: .zeroLevelsAndRouting, writesAllowed: false)
            rig.connect()
            rig.state.userLoadStandardSetup()
            rig.state.userSetMasterMute(true)
            rig.state.finishSending()
            XCTAssertTrue(rig.usb.writes.isEmpty, profile.displayName)
        }
    }

    func testAnUnknownInterfaceIsLeftAloneUntilTheQuestionIsAnswered() {
        let rig = TestRig(.scarlett18i8, reads: .zeroLevelsAndRouting)
        rig.connect()
        XCTAssertTrue(rig.state.showFirstLaunchPrompt)
        XCTAssertNil(rig.state.setup)
        XCTAssertTrue(rig.usb.writes.isEmpty)

        rig.state.userCompleteFirstLaunch(applyDefaults: false)
        rig.relaunch()
        XCTAssertFalse(rig.state.showFirstLaunchPrompt)
        XCTAssertNil(rig.state.setup)
        XCTAssertTrue(rig.usb.writes.isEmpty)

        rig.state.userLoadStandardSetup()
        rig.assertHolds(.standard(for: .scarlett18i8))
    }

    func testAnInterfaceThatReportsItsMixerIsTakenAsItIs() {
        let rig = TestRig(.scarlett18i20, reads: .real)
        var setup = MixerSetup.standard(for: .scarlett18i20)
        setup[0, 0].level = -12
        rig.usb.preset(setup.image(for: .scarlett18i20))
        rig.connect()
        XCTAssertFalse(rig.state.showFirstLaunchPrompt)
        XCTAssertEqual(rig.state.setup?[0, 0].level, -12)
        XCTAssertTrue(rig.usb.writes.isEmpty)
    }

    func testOutputLevelsAreReadAndNeverSentWhenConnecting() {
        let rig = TestRig(.scarlett18i8, reads: .zeroLevelsAndRouting)
        rig.usb.preset(.outputLevel(0), attenuationBytes(db: -30))
        rig.usb.preset(.outputLevel(1), attenuationBytes(db: -30))
        rig.connect()
        XCTAssertEqual(rig.state.pairAtten(leftWValue: 0), -30)
        rig.state.userLoadStandardSetup()
        rig.state.finishSending()
        XCTAssertFalse(rig.usb.writes.contains { $0.address.index == 0x0a00 })
    }

    func testChangesAreSentAndSurviveARelaunch() {
        let rig = TestRig(.scarlett18i8, reads: .zeroLevelsAndRouting)
        rig.connect()
        rig.state.userLoadStandardSetup()
        rig.state.edit { $0[2, 0].level = -7; $0.setStripSource(.adat1, channel: 5) }
        let setup = rig.state.setup
        rig.assertHolds(setup)
        rig.relaunch()
        XCTAssertEqual(rig.state.setup, setup)
        rig.assertHolds(setup)
    }

    func testUnpluggingSavesUnderTheModelThatWasThere() {
        let rig = TestRig(.scarlett18i8, reads: .zeroLevelsAndRouting)
        rig.connect()
        rig.state.userLoadStandardSetup()
        rig.state.edit { $0[0, 0].level = -9 }
        rig.state.disconnect(.disconnected("gone"))
        let store = SetupStore(defaults: rig.defaults)
        XCTAssertEqual(store.setup(for: .scarlett18i8)?.setup[0, 0].level, -9)
        XCTAssertNil(store.setup(for: .scarlett8i6))
    }

    func testDimKeepsTheFaderAndSurvivesARelaunch() {
        let rig = TestRig(.scarlett18i8, reads: .real)
        rig.connect()
        rig.state.userSetPairAtten(leftWValue: 0, db: -10)
        rig.state.userToggleDim()
        rig.relaunch()
        XCTAssertTrue(rig.state.dimEnabled)
        XCTAssertEqual(rig.state.pairAtten(leftWValue: 0), -10)
        XCTAssertEqual(rig.usb.stored(.outputLevel(1)), attenuationBytes(db: -28))
        rig.state.userToggleDim()
        rig.state.finishSending()
        XCTAssertEqual(rig.usb.stored(.outputLevel(1)), attenuationBytes(db: -10))
    }

    func testDimIsForgottenWhenTheInterfaceHasAnotherLevel() {
        let rig = TestRig(.scarlett18i8, reads: .real)
        rig.connect()
        rig.state.userToggleDim()
        rig.state.finishSending()
        rig.usb.preset(.outputLevel(0), attenuationBytes(db: -50))
        rig.usb.preset(.outputLevel(1), attenuationBytes(db: -50))
        rig.relaunch()
        XCTAssertFalse(rig.state.dimEnabled)
        XCTAssertEqual(rig.state.pairAtten(leftWValue: 0), -50)
    }

    private func monitor(_ rig: TestRig) -> Double {
        rig.state.finishSending()
        return levelDb(rig.usb.stored(.outputLevel(0)))
    }

    func testTheFrontPanelOnlyTurnsMonitorDownUntilTheKnobMoves() {
        let rig = TestRig(.scarlett18i20, reads: .real)
        rig.usb.preset(.outputLevel(0), attenuationBytes(db: -20))
        rig.usb.preset(.outputLevel(1), attenuationBytes(db: -20))
        rig.connect()
        func panel(_ knob: Double, dim: Bool = false, mute: Bool = false) {
            rig.state.applyFrontPanel(.init(potAttenuationDb: knob, dim: dim, mute: mute))
        }
        // The knob is all the way up but has never been moved.
        panel(0)
        XCTAssertEqual(monitor(rig), -20)
        panel(0, dim: true)
        XCTAssertEqual(monitor(rig), -38)
        panel(0, dim: true, mute: true)
        XCTAssertEqual(monitor(rig), -128)
        panel(0)
        XCTAssertEqual(monitor(rig), -20)
        // Both Dims together count once.
        rig.state.userToggleDim()
        panel(0, dim: true)
        XCTAssertEqual(monitor(rig), -38)
        rig.state.userToggleDim()
        panel(0)
        // Turning it down doesn't jump up to it; it picks the fader up below.
        panel(-1)
        XCTAssertEqual(monitor(rig), -20)
        panel(-21)
        XCTAssertEqual(monitor(rig), -21)
        panel(-5)
        XCTAssertEqual(monitor(rig), -5)
        XCTAssertEqual(rig.state.pairAtten(leftWValue: 0), -5)

        // Muted when quitting, not any more when starting again.
        panel(-5, mute: true)
        rig.relaunch()
        XCTAssertEqual(rig.state.pairAtten(leftWValue: 0), -5)
        panel(-5)
        XCTAssertEqual(monitor(rig), -5)

        rig.state.frontPanelControlsMonitor = false
        panel(-60, mute: true)
        XCTAssertEqual(monitor(rig), -5)
    }

    func testAnUnknownMonitorLevelIsLeftAlone() {
        let rig = TestRig(.scarlett18i20, reads: .real)
        rig.connect()
        rig.state.userSetPairAtten(leftWValue: 0, db: -3)
        rig.state.userSetOutputMute(wValue: 0, muted: true)
        rig.swap(to: .scarlett18i8, reads: .real)
        rig.usb.preset(.outputLevel(0), attenuationBytes(db: -40))
        rig.usb.fail { $0.index == 0x0a00 }
        rig.connect()
        rig.usb.fail(nil)
        XCTAssertFalse(rig.state.outputMuted(0))
        rig.state.userToggleDim()
        rig.state.applyFrontPanel(.init(potAttenuationDb: -10, dim: false, mute: false))
        XCTAssertEqual(monitor(rig), -40)
    }

    func testAnInterfaceThatDoesNotAnswerIsNotConnected() {
        let rig = TestRig(.scarlett18i8, reads: .real)
        rig.usb.fail { _ in true }
        rig.connect()
        XCTAssertFalse(rig.state.isConnected)
    }

    func testLoadingFromTheInterface() {
        let rig = TestRig(.scarlett18i20, reads: .real)
        rig.usb.preset(MixerSetup.standard(for: .scarlett18i20).image(for: .scarlett18i20))
        rig.connect()
        // Same source twice, and one channel turned down in a mono mix.
        rig.state.setMono(true, mixPair: 0)
        rig.state.finishSending()
        rig.usb.preset(.source(channel: 9), [0, 0])
        rig.usb.preset(.gain(channel: 0, bus: 0), gainBytes(db: -20))
        rig.usb.preset(.gain(channel: 0, bus: 1), gainBytes(db: -20))
        rig.state.userLoadFromDevice()
        XCTAssertEqual(rig.state.setup?[0, 0].level, -20)
        XCTAssertEqual(rig.state.setup?.isLinked(16), true)
        XCTAssertTrue(rig.state.monoMixPairs.isEmpty)
        rig.assertHolds(rig.state.setup)
    }

    func testTheLastUsedModelIsPreferred() {
        let rig = TestRig(.scarlett18i8, reads: .zeroLevelsAndRouting)
        rig.connect()
        var preferred: UInt16?
        let state = MixerState(autoConnect: false, defaults: rig.defaults) {
            preferred = $0
            throw ScarlettError.deviceNotFound(vid: 0, pid: 0)
        }
        state.attemptConnect()
        XCTAssertEqual(preferred, DeviceProfile.scarlett18i8.productID)
    }

    func testSavingToTheInterfaceFailsWhenAChangeCouldNotBeSent() async {
        let rig = TestRig(.scarlett18i8, reads: .zeroLevelsAndRouting)
        rig.connect()
        rig.state.userLoadStandardSetup()
        let saved = await rig.state.saveToFlash()
        XCTAssertTrue(saved)
        rig.usb.fail { $0.index == 0x3300 }
        rig.state.edit { $0.outputs[0] = .daw1 }
        let savedAgain = await rig.state.saveToFlash()
        XCTAssertFalse(savedAgain)
    }

    private nonisolated static let standalone = FakeTransport.Address(index: 0x3c00, value: 0x00f0)
    private nonisolated static let save = FakeTransport.Address(index: 0x3c00, value: 0x005a)

    /// Saves, and gives the requests for the standalone setting and saving,
    /// and what was logged, oldest first.
    private func saveToFlash(_ rig: TestRig) async -> (saved: Bool, requests: [FakeTransport.Request], log: [String]) {
        rig.state.clearDeviceEvents()
        let before = rig.usb.requests.count
        let saved = await rig.state.saveToFlash()
        let requests = rig.usb.requests.dropFirst(before).filter {
            switch $0 {
            case .get(_, let address, _), .set(_, let address, _): [Self.standalone, Self.save].contains(address)
            }
        }
        return (saved, requests, rig.state.deviceEvents.reversed().map(\.message))
    }

    func testSavingTurnsOnTheStandaloneSettingOfThe18i20() async {
        let rig = TestRig(.scarlett18i20, reads: .real)
        rig.connect()
        let get = FakeTransport.Request.get(cmd: 0x03, Self.standalone, length: 1)
        XCTAssertFalse(rig.usb.requests.contains(get), "not on connecting")
        let set = FakeTransport.Request.set(cmd: 0x03, Self.standalone, [0x01])
        let save = FakeTransport.Request.set(cmd: 0x03, Self.save, [0xa5])

        let first = await saveToFlash(rig)
        XCTAssertTrue(first.saved)
        XCTAssertEqual(first.requests, [get, set, get, save])
        XCTAssertEqual(first.log, ["Standalone setting was off, now turned on", "Saved to the interface"])

        let second = await saveToFlash(rig)
        XCTAssertTrue(second.saved)
        XCTAssertEqual(second.requests, [get, save])
        XCTAssertEqual(second.log, ["Standalone setting was already on", "Saved to the interface"])
    }

    func testAFailingStandaloneSettingDoesNotStopSaving() async {
        for writesOnly in [false, true] {
            let rig = TestRig(.scarlett18i20, reads: .real)
            rig.connect()
            rig.usb.fail(writesOnly: writesOnly) { $0 == Self.standalone }
            let result = await saveToFlash(rig)
            XCTAssertTrue(result.saved)
            XCTAssertEqual(rig.usb.writes.last?.address, Self.save)
            XCTAssertEqual(result.log, [
                writesOnly ? "Standalone setting was off, turning it on couldn't be confirmed: Failure()"
                           : "Standalone setting couldn't be read: Failure()",
                "Saved to the interface",
            ])
        }
    }

    func testTheStandaloneSettingIsLoggedEvenIfSavingFails() async {
        let rig = TestRig(.scarlett18i20, reads: .real)
        rig.connect()
        rig.usb.fail { $0 == Self.save }
        let result = await saveToFlash(rig)
        XCTAssertFalse(result.saved)
        XCTAssertEqual(result.log.first, "Standalone setting was off, now turned on")
    }

    func testOtherModelsSaveWithoutTheStandaloneSetting() async {
        for profile in DeviceProfile.all where profile != .scarlett18i20 {
            let rig = TestRig(profile, reads: .real)
            rig.connect()
            let result = await saveToFlash(rig)
            XCTAssertTrue(result.saved)
            XCTAssertEqual(result.requests, [.set(cmd: 0x03, Self.save, [0xa5])], profile.modelName)
            XCTAssertEqual(result.log, ["Saved to the interface"])
        }
    }

    func testAReadOnlyBuildSavesNothingToThe18i20() async {
        let rig = TestRig(.scarlett18i20, reads: .real, writesAllowed: false)
        rig.connect()
        let result = await saveToFlash(rig)
        XCTAssertFalse(result.saved)
        XCTAssertTrue(result.requests.isEmpty)
        XCTAssertTrue(rig.usb.writes.isEmpty)
    }

    func testHeadingsNameTheModelThatIsThere() {
        let rig = TestRig(.scarlett18i8, reads: .real), state = rig.state
        XCTAssertEqual(state.modelTitle, "Scarlett MixControl")
        rig.connect()
        XCTAssertEqual(state.modelTitle, "Scarlett 18i8")
        state.disconnect(.waiting)
        XCTAssertEqual(state.modelTitle, "Scarlett 18i8")
        state.disconnect(.noSoftwareMixer("Scarlett 2i4"))
        XCTAssertEqual(state.modelTitle, "Scarlett 2i4")
        XCTAssertEqual(state.notConnectedText, "No software mixer")
    }
}
