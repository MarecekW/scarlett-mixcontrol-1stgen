import XCTest
import ScarlettCore
import ScarlettTestSupport
@testable import ScarlettApp

/// A `MixerState` on a fake interface with empty preferences of its own.
@MainActor
final class TestRig {
    let usb: FakeTransport
    let defaults: UserDefaults
    let profile: DeviceProfile
    private(set) var state: MixerState
    private let suite = "scarlett.tests.\(UUID().uuidString)"
    private let open: () throws -> ScarlettDevice

    init(_ profile: DeviceProfile, reads: FakeTransport.Reads, writesAllowed: Bool = true) {
        let usb = FakeTransport(reads: reads)
        self.usb = usb
        self.profile = profile
        defaults = UserDefaults(suiteName: suite)!
        open = { ScarlettDevice(profile: profile, transport: usb, writesAllowed: writesAllowed) }
        state = MixerState(autoConnect: false, defaults: defaults, openDevice: open)
    }

    func connect() {
        state.attemptConnect()
        state.finishSending()
    }

    /// Quit and start the app again.
    func relaunch() {
        state.finishSending()
        state = MixerState(autoConnect: false, defaults: defaults, openDevice: open)
        usb.clearWrites()
        connect()
    }

    func assertHolds(_ setup: MixerSetup?, line: UInt = #line) {
        state.finishSending()
        guard let setup else { return XCTFail("no setup", line: line) }
        for (control, bytes) in setup.image(for: profile) {
            XCTAssertEqual(usb.stored(control), bytes, "\(control)", line: line)
        }
    }

    deinit { UserDefaults.standard.removePersistentDomain(forName: suite) }
}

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
        rig.state.edit { $0[2, 0].level = -7; $0.setSource(.adat1, channel: 5) }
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

    func testTheFrontPanelOnlyMakesItQuieterWhenConnecting() {
        let rig = TestRig(.scarlett18i20, reads: .real)
        rig.connect()
        rig.state.userSetPairAtten(leftWValue: 0, db: -20)
        rig.state.applyFrontPanel(.init(potAttenuationDb: 0, dim: false, mute: false))
        XCTAssertEqual(rig.state.pairAtten(leftWValue: 0), -20)
        rig.state.applyFrontPanel(.init(potAttenuationDb: -5, dim: false, mute: false))
        XCTAssertEqual(rig.state.pairAtten(leftWValue: 0), -5)
        rig.state.frontPanelControlsMonitor = false
        rig.state.applyFrontPanel(.init(potAttenuationDb: -60, dim: false, mute: false))
        XCTAssertEqual(rig.state.pairAtten(leftWValue: 0), -5)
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
}
