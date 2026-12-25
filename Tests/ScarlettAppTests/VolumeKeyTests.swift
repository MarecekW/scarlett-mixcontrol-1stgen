import AppKit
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

    // MARK: - Which presses are ours

    func testKeysAreOursOnlyWhileTheMacPlaysThroughTheScarlett() {
        let state = connected().state
        let scarlett = SoundOutput(name: "Scarlett 18i8 USB", isUSB: true, hasVolume: false)
        state.soundOutput = scarlett
        XCTAssertFalse(state.usesVolumeKeys)
        state.volumeKeysEnabled = true
        XCTAssertTrue(state.usesVolumeKeys)

        let others: [SoundOutput?] = [
            nil, .init(name: "MacBook Pro Speakers", isUSB: false, hasVolume: true),
            .init(name: "Scarlett 18i8 + Speakers", isUSB: false, hasVolume: false),
            .init(name: "Scarlett 18i8 USB", isUSB: true, hasVolume: true),
            .init(name: "Scarlett 8i6 USB", isUSB: true, hasVolume: false),
        ]
        for output in others {
            state.soundOutput = output
            XCTAssertFalse(state.usesVolumeKeys, "\(String(describing: output))")
        }

        state.soundOutput = scarlett
        state.pairAttens[0] = nil
        XCTAssertFalse(state.usesVolumeKeys)
        state.pairAttens[0] = -10
        state.disconnect(.waiting)
        XCTAssertFalse(state.usesVolumeKeys)
    }

    func testABuildThatOnlyReadsLeavesTheKeysAlone() {
        let rig = TestRig(.scarlett18i8, reads: .real, writesAllowed: false)
        rig.connect()
        rig.state.volumeKeysEnabled = true
        rig.state.soundOutput = .init(name: "Scarlett 18i8 USB", isUSB: true, hasVolume: false)
        XCTAssertFalse(rig.state.usesVolumeKeys)
    }

    private func event(_ code: Int32, isDown: Bool = true, isRepeat: Bool = false,
                       _ modifiers: NSEvent.ModifierFlags = [], subtype: Int32 = NX_SUBTYPE_AUX_CONTROL_BUTTONS,
                       at time: TimeInterval = ProcessInfo.processInfo.systemUptime) -> NSEvent {
        let data = Int(code) << 16 | Int(isDown ? NX_KEYDOWN : NX_KEYUP) << 8 | (isRepeat ? 1 : 0)
        return NSEvent.otherEvent(with: .systemDefined, location: .zero, modifierFlags: modifiers, timestamp: time,
                                  windowNumber: 0, context: nil, subtype: Int16(subtype), data1: data, data2: -1)!
    }

    func testReadingKeys() {
        let up = NX_KEYTYPE_SOUND_UP
        XCTAssertEqual(VolumeKeyPress(event(up)), .init(key: .up))
        XCTAssertEqual(VolumeKeyPress(event(NX_KEYTYPE_SOUND_DOWN, isRepeat: true)), .init(key: .down, isRepeat: true))
        XCTAssertEqual(VolumeKeyPress(event(NX_KEYTYPE_MUTE, .command)), .init(key: .mute))
        XCTAssertEqual(VolumeKeyPress(event(up, [.shift, .option])), .init(key: .up, isFine: true))
        XCTAssertEqual(VolumeKeyPress(event(up, [.shift, .capsLock])), .init(key: .up))
        for other in [event(up, .option), event(up, [.option, .capsLock]), event(up, isDown: false),
                      event(NX_KEYTYPE_PLAY), event(up, subtype: NX_SUBTYPE_AUX_MOUSE_BUTTONS)] {
            XCTAssertNil(VolumeKeyPress(other))
        }
    }

    func testEachPressCountsOnceAndOldOnesDont() {
        let state = connected().state, now = ProcessInfo.processInfo.systemUptime
        var shown = 0
        let keys = VolumeKeys(state: state) { shown += 1 }
        state.volumeKeysEnabled = true
        state.soundOutput = .init(name: "Scarlett 18i8 USB", isUSB: true, hasVolume: false)
        keys.handle(event(NX_KEYTYPE_SOUND_UP, at: now - 2))
        XCTAssertEqual(state.pairAtten(leftWValue: 0), -12)
        // Two keys, each from both monitors.
        for time in [now, now + 0.01, now, now + 0.01] { keys.handle(event(NX_KEYTYPE_SOUND_UP, at: time)) }
        let level = LevelScale.output.stepped(next, 1, of: 16)
        XCTAssertEqual(state.pairAtten(leftWValue: 0), level)
        state.soundOutput = nil
        keys.handle(event(NX_KEYTYPE_SOUND_UP, at: now + 0.02))
        XCTAssertEqual(state.pairAtten(leftWValue: 0), level)
        XCTAssertEqual(shown, 2)
    }

    func testItListensOnlyWhileTheKeysAreOurs() async throws {
        let state = connected().state, keys = VolumeKeys(state: state) {}
        state.soundOutput = .init(name: "Scarlett 18i8 USB", isUSB: true, hasVolume: false)
        for isOn in [true, false, true] {
            state.volumeKeysEnabled = isOn
            for _ in 0..<100 where keys.isListening != isOn { try await Task.sleep(for: .milliseconds(5)) }
            XCTAssertEqual(keys.isListening, isOn)
        }
        state.disconnect(.waiting)
        for _ in 0..<100 where keys.isListening { try await Task.sleep(for: .milliseconds(5)) }
        XCTAssertFalse(keys.isListening)
    }

    // MARK: - The bar

    func testBadges() throws {
        let state = connected().state, monitor = state.menuBarEligibleGroups[0], phones = state.menuBarEligibleGroups[1]
        XCTAssertFalse(state.isMono(monitor))
        XCTAssertNil(state.mutedSide(of: monitor))
        guard case .stereoMix(let mixPair) = state.routeChoice(ofPair: monitor) else { return XCTFail("Not a mix") }
        state.setMono(true, mixPair: mixPair)
        XCTAssertTrue(state.isMono(monitor))
        state.setRoute(.off, ofPair: monitor)
        XCTAssertFalse(state.isMono(monitor))

        state.userSetOutputMute(wValue: 0, muted: true)
        XCTAssertEqual(state.mutedSide(of: monitor), "L")
        XCTAssertNil(state.mutedSide(of: phones))
        state.userSetOutputMute(wValue: 1, muted: true)
        XCTAssertNil(state.mutedSide(of: monitor))
        state.userSetOutputMute(wValue: 0, muted: false)
        XCTAssertEqual(state.mutedSide(of: monitor), "R")
    }

    /// Measured on macOS 27.3: macOS's bar is 307 x 64 points, 11 below the
    /// top of its window, which is 367 x 151.
    func testOurBarCoversTheMacs() {
        let screen = CGRect(x: -998, y: 1117, width: 3440, height: 1440)
        let visible = CGRect(x: -998, y: 1117, width: 3440, height: 1410)
        let window = VolumeBarPanel.flipped(CGRect(x: 2095, y: -1410, width: 367, height: 151),
                                            firstScreen: CGRect(x: 0, y: 0, width: 1728, height: 1117))
        let macBar = CGRect(x: 2125, y: 2527 - 11 - 64, width: 307, height: 64)
        for found in [window, nil] {
            let ours = CGRect(origin: VolumeBarPanel.origin(over: found, screen: screen, visible: visible), size: VolumeBar.size)
            XCTAssertTrue(ours.contains(macBar.insetBy(dx: -5, dy: -5)))
            XCTAssertTrue(visible.contains(ours))
        }
    }
}
