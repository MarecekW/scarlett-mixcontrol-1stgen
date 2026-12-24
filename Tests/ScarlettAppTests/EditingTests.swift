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

    private let knobAt40 = HardwareMonitorState(potAttenuationDb: -40, dim: false, mute: false)

    func testUndoingAMonitorLevelDoesNothingOnceTheKnobHasMovedIt() {
        let state = connected(.scarlett18i20).state
        state.userSetPairAtten(leftWValue: 0, db: -10)
        state.applyFrontPanel(knobAt40)
        state.undo()
        XCTAssertEqual(state.pairAtten(leftWValue: 0), -40)
        state.redo()
        XCTAssertEqual(state.pairAtten(leftWValue: 0), -40)
    }

    func testAKnobTurnedDuringADragIsNotPartOfIt() {
        let state = connected(.scarlett18i20).state
        state.userSetPairAtten(leftWValue: 0, db: -5)
        state.setEditing(true)
        state.setLevel(-5, channel: 0, mix: 0)
        state.applyFrontPanel(knobAt40)
        state.setEditing(false)
        state.undo()
        XCTAssertEqual(state.setup?[0, 0].level, 0)
        XCTAssertEqual(state.pairAtten(leftWValue: 0), -40)
    }

    func testOutputLevelsUndoAndRedo() {
        let state = connected().state
        state.userSetPairAtten(leftWValue: 2, db: -10)
        state.undo()
        XCTAssertEqual(state.pairAtten(leftWValue: 2), 0)
        state.redo()
        XCTAssertEqual(state.pairAtten(leftWValue: 2), -10)
    }

    func testThereIsNoWayBackToNoSetup() {
        let rig = TestRig(.scarlett18i8, reads: .zeroLevelsAndRouting)
        rig.connect()
        XCTAssertNil(rig.state.setup)
        rig.state.userLoadStandardSetup()
        XCTAssertFalse(rig.state.canUndo)
        rig.state.edit { $0[0, 0].level = -3 }
        rig.state.userLoadFromDevice()
        XCTAssertFalse(rig.state.canUndo)
    }

    func testReconnectingDuringADragKeepsTheRestOneStep() {
        let rig = connected(), state = rig.state
        state.setEditing(true)
        state.setLevel(-1, channel: 0, mix: 0)
        rig.connect()
        for level in 2...20 { state.setLevel(-Double(level), channel: 0, mix: 0) }
        state.setEditing(false)
        XCTAssertEqual(state.history.undoSteps.count, 1)
    }

    func testHistory() {
        var history = UndoHistory<Int>()
        history.end(1)
        XCTAssertNil(history.undo())
        for value in 1...150 {
            history.begin(value - 1)
            history.end(value)
        }
        XCTAssertEqual(history.undoSteps.count, 100)
        XCTAssertEqual(history.undo(), .init(before: 149, after: 150))
        history.begin(149)
        history.end(7)
        XCTAssertNil(history.redo())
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

    func testMovingAFaderToOffKeepsTheOthersInSight() {
        let state = connected().state
        state.edit { $0.link(channel: 2); $0[0, 0].level = -30; $0[2, 0].level = -10 }
        state.selection = [0, 2]
        state.setLevel(MixGain.floorDb, channel: 0, mix: 0)
        XCTAssertEqual([0, 2].map { state.setup![$0, 0].level }, [MixGain.floorDb, -40])
        state.undo()
        XCTAssertEqual([0, 2].map { state.setup![$0, 0].level }, [-30, -10])
    }

    func testResettingAFaderSetsTheSelectionToTheSameLevel() {
        let state = connected().state
        state.edit { $0[0, 0].level = -30; $0[1, 0].level = -10 }
        state.selection = [0, 1]
        state.resetLevel(channel: 0, mix: 0)
        XCTAssertEqual([0, 1].map { state.setup![$0, 0].level }, [0, 0])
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
        state.selection = [3]
        state.toggleLink(channel: 3)
        XCTAssertEqual(state.selection, [2])
        state.selection = [0, 2]
        state.toggleLink(channel: 2)
        XCTAssertFalse(state.setup!.isLinked(0) || state.setup!.isLinked(2))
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

    func testTheFrontPanelMasterMuteAndDigitalOutputs() {
        let state = connected(.scarlett18i20).state
        var reading = PeakReading.empty
        reading.mixer[0] = -10
        state.applyFrontPanel(.init(potAttenuationDb: 0, dim: true, mute: false))
        XCTAssertEqual(state.outputLevel(0, in: reading), -28)
        state.applyFrontPanel(.init(potAttenuationDb: 0, dim: false, mute: true))
        XCTAssertEqual(state.outputLevel(0, in: reading), -.infinity)
        let digital = state.profile.physicalOutputs.map(\.wValue).first { !state.profile.hasGainStage(wValue: $0) }!
        state.edit { $0.outputs[digital] = .m1 }
        XCTAssertEqual(state.outputLevel(digital, in: reading), -10)
        state.userSetMasterMute(true)
        XCTAssertEqual(state.outputLevel(digital, in: reading), -.infinity)
        XCTAssertEqual(state.sourceLevel(ofOutput: digital, in: reading), -10)
    }

    func testMonoNamesEverythingElseThatPlaysTheMix() {
        let state = connected().state
        state.edit { ($0.outputs[2], $0.outputs[3]) = (.m1, .m2); ($0.outputs[4], $0.outputs[5]) = (.m3, .m4) }
        state.userSetCaptureRoute(channel: 6, to: .m2)
        XCTAssertEqual(state.listeners(toMix: 0, except: state.physicalOutputGroups[0]), ["Phones 1", "DAW input 7"])
    }

    // MARK: - Channel list

    func testUnusedAndDigitalChannelsStartHiddenAndChoicesAreKept() {
        let rig = TestRig(.scarlett18i6, reads: .zeroLevelsAndRouting)
        rig.connect()
        rig.state.userLoadStandardSetup()
        XCTAssertEqual(rig.state.otherStrips, [0, 1, 2, 3, 4, 5, 6, 7, 16])
        rig.state.setShown(false, channels: [0])
        rig.state.togglePin(channel: 14)   // S/PDIF: pinning shows it
        XCTAssertEqual(rig.state.pinnedStrips, [14])
        rig.relaunch()
        XCTAssertEqual(rig.state.pinnedStrips, [14])
        XCTAssertEqual(rig.state.otherStrips, [1, 2, 3, 4, 5, 6, 7, 16])
    }

    func testAllChannelsInUseOnTheInterfaceAreShown() {
        let rig = TestRig(.scarlett18i6, reads: .real)
        rig.usb.preset(MixerSetup.standard(for: .scarlett18i6).image(for: .scarlett18i6))
        rig.connect()
        XCTAssertEqual(rig.state.otherStrips.sorted(), rig.state.setup?.strips)
    }

    func testStripsStayInViewWhenTheirSourcesChange() {
        let state = connected().state
        state.setStripSource(.spdif1, channel: 3)
        XCTAssertTrue(state.isShown(3))
        state.setStripSource(.spdif1, channel: 4)   // swaps them
        XCTAssertEqual(state.setup?.channels[3].source, .analog5)
        state.setStripSource(.analog5, channel: 4)
        XCTAssertEqual(state.otherStrips.sorted(), Array(0..<8) + [16])
    }

    func testAFreedChannelIsNotSelected() {
        let state = connected().state
        state.addChannel(.spdif1, isStereo: false)
        state.undo()
        XCTAssertEqual(state.selection, [])
        state.redo()
        state.selection = [0, 8]
        state.edit { $0.removeStrip(8) }   // from the strip's source menu
        XCTAssertEqual(state.selection, [0])
    }

    func testRemovingSeveralChannels() {
        let rig = connected(), state = rig.state
        state.toggleLink(channel: 0)
        state.selection = [0, 3, 16]
        state.removeChannels(3)
        XCTAssertEqual(state.otherStrips, [2, 4, 5, 6, 7])
        rig.assertHolds(state.setup)
    }

    func testAPinDoesNotOutliveItsChannel() {
        let state = connected().state
        state.togglePin(channel: 3)
        state.removeChannels(3)
        state.undo()
        XCTAssertEqual(state.pinnedStrips, [3])
        state.redo()
        state.toggleLink(channel: 2)
        XCTAssertEqual(state.pinnedStrips, [])
    }

    func testAddingAndRemovingAChannel() {
        let rig = connected(), state = rig.state
        state.togglePin(channel: 8)   // left over from an earlier channel there
        XCTAssertEqual(state.addChannel(.daw3, isStereo: true), 8)
        XCTAssertEqual(state.selection, [8])
        XCTAssertEqual(state.otherStrips, Array(0..<8) + [16, 8])   // by source: DAW 1+2 first
        XCTAssertNil(state.addChannel(.daw4, isStereo: false))      // in use
        rig.assertHolds(state.setup)

        state.removeChannels(8)
        XCTAssertEqual(state.selection, [])
        XCTAssertFalse(state.isShown(8))
        rig.assertHolds(state.setup)
        state.undo()
        XCTAssertTrue(state.isShown(8))
        XCTAssertEqual(state.setup?.sources(ofStrip: 8), [.daw3, .daw4])
    }

    func testLinkedPairsAreShownAndPinnedTogether() {
        let state = connected().state
        state.setShown(false, channels: [0])
        state.togglePin(channel: 1)
        state.toggleLink(channel: 1)
        XCTAssertTrue(state.isShown(0))   // the other side was
        XCTAssertEqual(state.pinnedStrips, [0])
        state.toggleLink(channel: 0)
        XCTAssertEqual(state.pinnedStrips, [1])

        state.toggleLink(channel: 0)
        state.togglePin(channel: 0)
        state.toggleLink(channel: 0)
        XCTAssertEqual(state.pinnedStrips, [])
        state.toggleLink(channel: 0)
        state.setShown(false, channels: [0])
        state.toggleLink(channel: 0)
        XCTAssertFalse(state.isShown(0) || state.isShown(1))
    }

    func testASplitMixKnowsWhereItsPlayed() {
        let state = connected().state
        state.setRoute(.stereoMix(1), ofPair: state.physicalOutputGroups[1])
        state.edit { $0.splitMix(pair: 1) }
        XCTAssertEqual(state.listeners(toMix: 2), ["Phones 1"])
        XCTAssertEqual(state.listeners(toMix: 3), ["Phones 1"])
        XCTAssertEqual(state.listeners(toMix: 6), [])
    }

    func testHidingKeepsTheSoundAndMarksAHiddenSolo() {
        let state = connected().state
        state.selection = [0, 1]
        state.toggleSolo(channel: 0, mix: 0)
        XCTAssertFalse(state.hasHiddenSolo(inMix: 0))
        let setup = state.setup
        state.setShown(false, channels: [0])
        XCTAssertEqual(state.setup, setup)
        XCTAssertEqual(state.selection, [1])
        XCTAssertTrue(state.hasHiddenSolo(inMix: 0))
        XCTAssertFalse(state.hasHiddenSolo(inMix: 2))
    }

    func testStripGroups() {
        let groups = connected().state.stripGroups
        XCTAssertEqual(groups.map(\.title), ["Analog", "DAW"])
        XCTAssertEqual(groups.flatMap(\.strips), Array(0..<8) + [16])
    }

    func testOutputsStayInViewAndChannelsGetTheRest() {
        for (width, outputs) in [(676.0, 3), (956, 10), (300, 10)] {
            let widths = DeskWidths(available: width, pinned: 2, channels: 16, outputs: outputs)
            XCTAssertLessThanOrEqual(widths.outputs, width / 2)
            XCTAssertEqual(widths.pinned + widths.channels + widths.outputs + 2 * DeskWidths.gap, width, accuracy: 0.01)
        }
        XCTAssertEqual(DeskWidths(available: 2000, pinned: 0, channels: 3, outputs: 2).channels, 220)
    }

    func testTheCopiedLogHasNoSerialNumber() {
        let rig = connected()
        rig.state.serial = "A1B2C3"
        rig.state.logEvent(.warning, "USB", "Something")
        XCTAssertTrue(rig.state.logText.contains("Scarlett 18i8"))
        XCTAssertTrue(rig.state.logText.contains("Something"))
        XCTAssertFalse(rig.state.logText.contains("A1B2C3"))
    }

    func testTheCopiedLogNamesNoModelThatIsntThere() {
        let rig = TestRig(.scarlett18i20, reads: .real)
        XCTAssertTrue(rig.state.logText.hasPrefix("Not connected, Scarlett MixControl"))
        XCTAssertFalse(rig.state.logText.contains("8i6"))
        rig.connect()
        XCTAssertTrue(rig.state.logText.hasPrefix("Scarlett 18i20, firmware"))
    }

    func testOutputPeaksStayWhereTheyWerePlayed() {
        let state = connected().state
        var reading = PeakReading.empty
        reading.mixer[0] = -10
        state.show(reading)
        XCTAssertEqual(state.outputPeak(0), -10)
        state.userSetPairAtten(leftWValue: 0, db: -20)
        XCTAssertEqual(state.outputPeak(0), -10)
        XCTAssertEqual(state.outputLevel(0, in: state.peaks), -30)
        state.clearOutputPeak(0)
        state.show(reading)
        XCTAssertEqual(state.outputPeak(0), -30)
        state.clearMaxPeaks()
        XCTAssertEqual(state.outputPeak(0), -.infinity)
    }

    func testClippingStaysWithTheOutputThatPlayedIt() {
        let state = connected().state
        state.edit { setup in
            for output in [0, 1, 2, 3] as [UInt16] { setup.outputs[output] = output % 2 == 0 ? .m1 : .m2 }
            (setup.outputs[4], setup.outputs[5]) = (.m3, .m4)
        }
        var reading = PeakReading.empty
        reading.mixer[0] = 0
        state.show(reading)
        XCTAssertEqual(state.clippedOutputs, [0, 2])
        state.clearOutputPeak(0)
        XCTAssertEqual(state.clippedOutputs, [2])
        state.edit { ($0.outputs[2], $0.outputs[4]) = (.m3, .m1) }
        state.show(.empty)
        XCTAssertEqual(state.clippedOutputs, [2])
        state.clearMaxPeaks()
        XCTAssertEqual(state.clippedOutputs, [])
    }

    func testWidthIsOnlySetOnStereoStrips() throws {
        let state = connected().state
        let before = try XCTUnwrap(state.setup)
        XCTAssertTrue(before.isLinked(16) && !before.isLinked(0))
        state.selection = [0, 16]
        state.setWidth(0.5, channel: 16, mix: 0)
        XCTAssertEqual(state.setup?[16, 0].width, 0.5)
        XCTAssertEqual(state.setup?[0, 0].width, 1)
        state.setWidth(1, channel: 16, mix: 0)
        XCTAssertEqual(state.setup, before)
    }

    func testWhichEndOfTheWidthADragTakes() {
        func isLeftEnd(_ start: CGFloat, _ moved: CGFloat, _ position: Double) -> Bool {
            Adjustable.isLeftEnd(start: start, moved: moved, middle: 30, position: position)
        }
        XCTAssertTrue(isLeftEnd(5, 3, 1) && isLeftEnd(5, -3, 1))
        XCTAssertFalse(isLeftEnd(55, 3, 1) || isLeftEnd(55, -3, 1))
        // Closed: whichever way it goes, it opens.
        XCTAssertTrue(isLeftEnd(32, -3, 0))
        XCTAssertFalse(isLeftEnd(28, 3, 0))
    }
}
