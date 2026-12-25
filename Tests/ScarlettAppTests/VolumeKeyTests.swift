import XCTest
import ScarlettCore
import ScarlettTestSupport
@testable import ScarlettApp

@MainActor
final class VolumeKeyTests: XCTestCase {
    /// Every output at -12 dB, which is between two steps.
    private func connected(_ profile: DeviceProfile = .scarlett18i8) -> TestRig {
        let rig = TestRig(profile, reads: .real)
        rig.usb.preset(MixerSetup.standard(for: profile).image(for: profile))
        for output in profile.physicalOutputs where profile.hasGainStage(wValue: output.wValue) {
            rig.usb.preset(.outputLevel(output.wValue), attenuationBytes(db: -12))
        }
        rig.connect()
        rig.usb.clearWrites()
        return rig
    }

    /// To a tenth, as levels are in the app.
    private func level(_ rig: TestRig, _ output: UInt16) -> Double {
        rig.state.finishSending()
        return LevelScale.output.clamped(levelDb(rig.usb.stored(.outputLevel(output))))
    }

    private func isMuted(_ rig: TestRig, _ output: UInt16) -> Bool {
        rig.state.finishSending()
        return rig.usb.stored(.outputMute(output))[0] != 0
    }

    private let next = LevelScale.output.stepped(-12, 1, of: 16)

    func testOnlyTheChosenOutputChanges() {
        let rig = connected()
        rig.state.userSetVolumeKeyPair(label: "Phones 1")
        rig.state.press(.init(key: .up))
        rig.state.press(.init(key: .mute))
        XCTAssertEqual((0...5).map { level(rig, $0) }, [-12, -12, next, next, -12, -12])
        XCTAssertEqual((0...5).map { isMuted(rig, $0) }, [false, false, true, true, false, false])
    }

    func testFineStepsAreSmaller() {
        let state = connected().state
        state.press(.init(key: .up, isFine: true))
        XCTAssertEqual(state.pairAtten(leftWValue: 0), LevelScale.output.stepped(-12, 1, of: 64))
        XCTAssertLessThan(state.pairAtten(leftWValue: 0), next)
    }

    func testMute() {
        let rig = connected(), state = rig.state
        state.press(.init(key: .mute))
        state.press(.init(key: .mute, isRepeat: true))
        XCTAssertTrue(isMuted(rig, 0) && isMuted(rig, 1))
        state.press(.init(key: .down))
        XCTAssertTrue(isMuted(rig, 0) && isMuted(rig, 1))
        XCTAssertLessThan(level(rig, 0), -12)
        state.press(.init(key: .up))
        XCTAssertFalse(isMuted(rig, 0) || isMuted(rig, 1))
    }

    func testOneMutedSideStaysMuted() {
        let rig = connected(), state = rig.state
        state.userSetOutputMute(wValue: 1, muted: true)
        state.press(.init(key: .up))
        XCTAssertEqual([isMuted(rig, 0), isMuted(rig, 1)], [false, true])
        state.press(.init(key: .mute))
        XCTAssertEqual([isMuted(rig, 0), isMuted(rig, 1)], [true, true])
        state.press(.init(key: .mute))
        XCTAssertEqual([isMuted(rig, 0), isMuted(rig, 1)], [false, false])
    }

    func testDimStaysOn() {
        let rig = connected()
        rig.state.userToggleDim()
        rig.state.press(.init(key: .up))
        XCTAssertEqual(rig.state.pairAtten(leftWValue: 0), next)
        XCTAssertEqual(level(rig, 0), next - MixerState.dimDb, accuracy: 0.05)
    }

    func testNothingChangesWhileEverythingIsMuted() {
        let rig = connected(.scarlett18i20), state = rig.state
        let keys: [VolumeKeyPress] = [.init(key: .up), .init(key: .down), .init(key: .mute)]
        state.userSetMasterMute(true)
        keys.forEach(state.press)
        state.userSetMasterMute(false)
        state.applyFrontPanel(.init(potAttenuationDb: 0, dim: false, mute: true))
        keys.forEach(state.press)
        state.applyFrontPanel(.init(potAttenuationDb: 0, dim: false, mute: false))
        XCTAssertEqual(level(rig, 0), -12)
        XCTAssertFalse(isMuted(rig, 0) || state.masterMuted)
        // The front panel only mutes Monitor.
        state.applyFrontPanel(.init(potAttenuationDb: 0, dim: false, mute: true))
        let other = state.menuBarEligibleGroups[1]
        state.userSetVolumeKeyPair(label: other.label)
        state.press(.init(key: .up))
        XCTAssertEqual(level(rig, other.outputs[0].wValue), next)
    }

    func testAnUnknownLevelIsLeftAlone() {
        let rig = connected()
        rig.state.pairAttens[0] = nil
        rig.state.press(.init(key: .up))
        rig.state.press(.init(key: .mute))
        XCTAssertEqual(level(rig, 0), -12)
        XCTAssertFalse(isMuted(rig, 0))
    }

    func testKeysAreNotUndone() {
        let state = connected().state
        state.press(.init(key: .up))
        XCTAssertFalse(state.canUndo)
        state.setEditing(true)
        state.setLevel(-5, channel: 0, mix: 0)
        state.press(.init(key: .up))
        let level = state.pairAtten(leftWValue: 0)
        state.setEditing(false)
        state.undo()
        XCTAssertEqual(state.setup?[0, 0].level, 0)
        XCTAssertEqual(state.pairAtten(leftWValue: 0), level)
    }

    func testChoicesAreKeptForEachModel() {
        let rig = connected()
        XCTAssertFalse(rig.state.volumeKeysEnabled)
        XCTAssertEqual(rig.state.volumeKeyPair?.label, "Monitor")
        rig.state.volumeKeysEnabled = true
        rig.state.userSetVolumeKeyPair(label: "Phones 2")
        rig.relaunch()
        XCTAssertTrue(rig.state.volumeKeysEnabled)
        XCTAssertEqual(rig.state.volumeKeyPair?.label, "Phones 2")
        rig.swap(to: .scarlett8i6, reads: .real)
        rig.connect()
        XCTAssertEqual(rig.state.volumeKeyPair?.label, "Monitor")
        rig.defaults.set("S/PDIF", forKey: "scarlett.volumeKeyOutput.v1.\(rig.profile.productID)")
        rig.relaunch()
        XCTAssertEqual(rig.state.volumeKeyPair?.label, "Monitor")
    }
}
