import XCTest
import ScarlettCore
import ScarlettTestSupport
@testable import ScarlettApp

@MainActor
final class EditingTests: XCTestCase {
    private func connected(_ profile: DeviceProfile = .scarlett18i8) -> TestRig {
        let rig = TestRig(profile, reads: .real)
        rig.usb.preset(MixerSetup.standard(for: profile).image(for: profile))
        rig.connect()
        return rig
    }

    // MARK: - Undo

    func testADragIsOneStep() {
        let rig = connected(), state = rig.state
        state.setEditing(true)
        for level in stride(from: -1.0, through: -20, by: -1) { state.setLevel(level, channel: 0, mix: 0) }
        state.setEditing(false)
        XCTAssertEqual(state.setup?[0, 0].level, -20)
        state.undo()
        XCTAssertEqual(state.setup?[0, 0].level, 0)
        XCTAssertFalse(state.canUndo)
        rig.assertHolds(state.setup)
        state.redo()
        XCTAssertEqual(state.setup?[0, 0].level, -20)
        rig.assertHolds(state.setup)
    }

    func testAClickThatChangesNothingIsNoStep() {
        let state = connected().state
        state.setEditing(true)
        state.setEditing(false)
        state.edit { _ in }
        XCTAssertFalse(state.canUndo)
    }

    func testUndoLeavesALevelAloneThatMovedByOtherMeans() {
        let rig = connected(.scarlett18i20), state = rig.state
        state.userSetPairAtten(leftWValue: 0, db: -10)
        state.edit { $0[0, 0].level = -5 }
        state.applyFrontPanel(.init(potAttenuationDb: -40, dim: false, mute: false))
        state.undo()
        XCTAssertEqual(state.setup?[0, 0].level, 0)
        XCTAssertEqual(state.pairAtten(leftWValue: 0), -40)
    }

    func testUndoingAPresetBringsBackSetupInputsAndName() throws {
        let state = connected().state
        state.userSetCaptureRoute(channel: 0, to: .m1)
        state.edit { $0[0, 0].level = -5 }
        let setup = state.setup
        state.userSavePreset(name: "Mine")
        state.userLoadStandardSetup()
        XCTAssertEqual(state.loadedPresetName, MixerState.standardSetupName)
        state.undo()
        XCTAssertEqual(state.setup, setup)
        XCTAssertEqual(state.usbInputs[0], .m1)
        XCTAssertEqual(state.loadedPresetName, "Mine")
        XCTAssertFalse(state.loadedPresetModified)
    }

    func testReconnectingClearsUndo() {
        let rig = connected()
        rig.state.edit { $0[0, 0].level = -5 }
        rig.connect()
        XCTAssertFalse(rig.state.canUndo)
    }

    // MARK: - Selection

    func testSelecting() {
        let state = connected().state, visible = [0, 1, 2, 3, 16]
        state.select(channel: 1, in: visible)
        state.select(channel: 3, through: true, in: visible)
        XCTAssertEqual(state.selection, [1, 2, 3])
        state.select(channel: 2, adding: true, in: visible)
        XCTAssertEqual(state.selection, [1, 3])
        state.select(channel: 1, in: visible)
        XCTAssertEqual(state.selection, [1])
        state.select(channel: 1, in: visible)
        XCTAssertEqual(state.selection, [])
    }

    func testSelectedFadersKeepTheirDistanceAndNeverComeOnByThemselves() {
        let state = connected().state
        state.edit { $0[1, 0].level = -6; $0[2, 0].level = MixGain.floorDb }
        state.selection = [0, 1, 2]
        state.setEditing(true)
        for level in [-10.0, -80, 6, -3] { state.setLevel(level, channel: 0, mix: 0) }
        state.setEditing(false)
        XCTAssertEqual([0, 1, 2].map { state.setup![$0, 0].level }, [-3, -9, MixGain.floorDb])
        // Bringing one up from off doesn't push the others up.
        state.setLevel(0, channel: 2, mix: 0)
        XCTAssertEqual([0, 1, 2].map { state.setup![$0, 0].level }, [-3, -9, 0])
    }

    func testActionsApplyToTheSelectionOnlyFromInsideIt() {
        let state = connected().state
        state.selection = [0, 1]
        state.toggleMute(channel: 0, mix: 0)
        XCTAssertEqual([0, 1, 2].map { state.setup![$0, 0].isMuted }, [true, true, false])
        state.toggleMute(channel: 2, mix: 0)
        XCTAssertEqual([0, 1, 2].map { state.setup![$0, 0].isMuted }, [true, true, true])
        state.selection = []
        state.soloOnly(channel: 3, mix: 0)
        XCTAssertEqual(state.setup!.strips.filter { state.setup![$0, 0].isSoloed }, [3])
        state.edit { $0[3, 0].level = -8 }
        state.copySends(of: 3, from: 0, to: [2, 4]) { $1.level = $0.level }
        XCTAssertEqual([0, 2, 4, 6].map { state.setup![3, $0].level }, [-8, -8, -8, 0])
    }

    func testLinkingDropsTheRightChannelFromTheSelection() {
        let state = connected().state
        state.selection = [0, 1]
        state.toggleLink(channel: 0)
        XCTAssertEqual(state.selection, [0])
    }

    // MARK: - Outputs

    func testOutputMetersFollowFaderDimAndMutes() {
        let state = connected().state
        var reading = PeakReading.empty
        reading.mixer[0] = -10
        XCTAssertEqual(state.outputLevel(0, in: reading), -10)
        state.userSetPairAtten(leftWValue: 0, db: -5)
        state.userToggleDim()
        XCTAssertEqual(state.outputLevel(0, in: reading), -33)
        state.userSetOutputMute(wValue: 0, muted: true)
        XCTAssertEqual(state.outputLevel(0, in: reading), -.infinity)
    }
}
