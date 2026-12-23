import XCTest
@testable import ScarlettCore

final class MixerSetupTests: XCTestCase {
    private var setup = MixerSetup(profile: .scarlett18i8)

    private func gains(_ s: MixerSetup, _ ch: Int, pair: Int = 0, mono: Set<Int> = []) -> [Double] {
        [s.gain(channel: ch, bus: pair * 2, monoMixPairs: mono),
         s.gain(channel: ch, bus: pair * 2 + 1, monoMixPairs: mono)]
    }

    private func assertSameGains(_ a: MixerSetup, _ b: MixerSetup, channels: [Int], line: UInt = #line) {
        for ch in channels {
            for bus in a.mixes.indices {
                XCTAssertEqual(a.gain(channel: ch, bus: bus), b.gain(channel: ch, bus: bus),
                               accuracy: 1e-6, "channel \(ch) bus \(bus)", line: line)
            }
        }
    }

    func testPanOnlyTurnsTheOtherSideDown() {
        XCTAssertEqual(gains(setup, 0), [0, 0])
        setup[0, 0].pan = -1
        XCTAssertEqual(gains(setup, 0), [0, -128])
        setup[0, 0].pan = 0.5
        XCTAssertEqual(gains(setup, 0)[0], -6.02, accuracy: 0.01)
        XCTAssertEqual(gains(setup, 0)[1], 0)
    }

    func testNoWidthOrBalanceIsLouderThanTheFader() {
        setup.link(channel: 0)
        for width in stride(from: 0.0, through: 1, by: 0.1) {
            for pan in stride(from: -1.0, through: 1, by: 0.1) {
                setup[0, 0].width = width
                setup[0, 0].pan = pan
                for bus in 0...1 {
                    // Both sides carrying the same signal is the loudest case.
                    let sum = [0, 1].map { MixGain.factor(db: setup.gain(channel: $0, bus: bus)) }.reduce(0, +)
                    XCTAssertLessThanOrEqual(sum, 1 + 1e-9, "width \(width) pan \(pan)")
                }
            }
        }
    }

    func testMonoIsHalfOfEachSide() {
        XCTAssertEqual(gains(setup, 0, mono: [0]), [0, 0])
        setup.link(channel: 2)
        for ch in [2, 3] {
            for gain in gains(setup, ch, mono: [0]) { XCTAssertEqual(gain, -6.02, accuracy: 0.01) }
        }
        XCTAssertEqual(gains(setup, 2, pair: 1, mono: [0]), [0, -128])
    }

    func testLinkingUsesTheQuieterLevel() {
        setup[0, 0].level = 0
        setup[1, 0].level = -30
        setup[1, 2].isMuted = true
        setup.link(channel: 1)
        XCTAssertEqual(setup.strips.prefix(2), [0, 2])
        XCTAssertEqual(gains(setup, 0), [-30, -128])
        XCTAssertEqual(gains(setup, 1), [-128, -30])
        XCTAssertTrue(setup[0, 2].isMuted)
        XCTAssertFalse(setup[0, 0].isMuted)
    }

    func testLinkingFillsAnEmptyRightSideOnlyWithAFreeSource() {
        setup.channels[0].source = .analog5
        setup.channels[2].source = .daw1
        setup.channels[7].source = .daw2
        setup.link(channel: 0)
        setup.link(channel: 2)
        XCTAssertEqual(setup.channels[1].source, .analog6)
        XCTAssertEqual(setup.channels[3].source, .off)
        XCTAssertEqual(setup.channels[7].source, .daw2)
    }

    func testUnlinkingSoundsTheSame() {
        setup.link(channel: 0)
        setup.splitMix(pair: 3)
        setup[0, 0] = .init(level: -4, pan: 0.3, width: 0.4)
        setup[0, 2] = .init(level: 6, pan: -1, width: 1)
        setup[0, 4] = .init(level: -10, width: 0, isMuted: true)
        setup[0, 7].level = 3
        var unlinked = setup
        unlinked.unlink(channel: 1)
        XCTAssertFalse(unlinked.isLinked(0))
        assertSameGains(setup, unlinked, channels: [0, 1])
        unlinked[0, 4].isMuted = false
        setup[0, 4].isMuted = false
        assertSameGains(setup, unlinked, channels: [0])
    }

    func testUnlinkingKeepsTheSidesOfAFaderThatIsOff() {
        setup.link(channel: 0)
        setup[0, 0].level = MixGain.floorDb
        setup.unlink(channel: 0)
        XCTAssertEqual([setup[0, 0].pan, setup[1, 0].pan], [-1, 1])
        XCTAssertEqual(setup[0, 0].level, MixGain.floorDb)
    }

    func testSplittingAMixKeepsTheGainsOfSingleChannels() {
        setup[0, 0] = .init(level: -3, pan: -0.5)
        setup[1, 0] = .init(level: 2, isMuted: true)
        let before = setup
        setup.splitMix(pair: 0)
        XCTAssertEqual(setup.mixTabs.prefix(3), [0, 1, 2])
        assertSameGains(before, setup, channels: [0, 1])
        setup[1, 0].isMuted = false
        XCTAssertEqual(gains(setup, 1), [2, -128])
        setup[0, 1].level = -20
        XCTAssertEqual(gains(setup, 0), [-3, -20])
    }

    func testAMonoMixTakesHalfOfEachSideOfAPair() {
        setup.link(channel: 0)
        setup[0, 0].level = -10
        setup.splitMix(pair: 0)
        for ch in [0, 1] {
            for gain in gains(setup, ch) { XCTAssertEqual(gain, -16.02, accuracy: 0.01) }
        }
    }

    func testJoiningKeepsTheLeftMix() {
        setup.splitMix(pair: 0)
        XCTAssertFalse(setup.joiningLosesSettings(pair: 0))
        setup[3, 0].level = -7
        XCTAssertTrue(setup.joiningLosesSettings(pair: 0))
        setup.joinMix(pair: 0)
        XCTAssertEqual(gains(setup, 3), [-7, -7])
    }

    func testMuteAndSoloStayInTheirMix() {
        setup[0, 0].isMuted = true
        setup[1, 2].isSoloed = true
        XCTAssertEqual(gains(setup, 0), [-128, -128])
        XCTAssertEqual(gains(setup, 0, pair: 1), [-128, -128])
        XCTAssertEqual(gains(setup, 1, pair: 1), [0, 0])
        XCTAssertEqual(gains(setup, 0, pair: 2), [0, 0])
    }

    func testASourceFeedsOneChannelOnly() {
        setup.setStripSource(.daw1, channel: 0)
        setup.setStripSource(.daw1, channel: 5)
        XCTAssertEqual(setup.channels[0].source, .off)
        XCTAssertEqual(setup.channels[5].source, .daw1)
    }

    func testCopyingAMix() {
        setup[0, 0] = .init(level: -9, pan: 0.2, isMuted: true)
        setup.copyMix(from: 0, to: 2)
        XCTAssertEqual(setup[0, 2], setup[0, 0])
        setup.splitMix(pair: 2)
        setup.copyMix(from: 0, to: 4)
        XCTAssertNotEqual(setup[0, 4], setup[0, 0])
    }

    func testSurvivesSavingAndRejectsOtherModels() throws {
        setup.link(channel: 4)
        setup.splitMix(pair: 1)
        setup.outputs = [0: .m1, 1: .m2]
        setup.channels[4].color = 3
        let copy = try JSONDecoder().decode(MixerSetup.self, from: JSONEncoder().encode(setup))
        XCTAssertEqual(copy, setup)
        XCTAssertTrue(copy.isValid(for: .scarlett18i8))
        XCTAssertFalse(copy.isValid(for: .scarlett18i20))
        XCTAssertFalse(copy.isValid(for: .scarlett8i6))
    }

    func testUndoingAPairChangeGivesAnEqualSetup() {
        let before = MixerSetup.standard(for: .scarlett18i8)
        var setup = before
        setup.unlink(channel: 16)
        setup.link(channel: 16)
        setup.splitMix(pair: 1)
        setup.joinMix(pair: 1)
        XCTAssertEqual(setup, before)
    }

    func testASetupWithImpossibleValuesIsNotValid() {
        let profile = DeviceProfile.scarlett18i8
        let good = MixerSetup.standard(for: profile)
        XCTAssertTrue(good.isValid(for: profile))
        var twice = good
        twice.channels[9].source = .analog1
        XCTAssertFalse(twice.isValid(for: profile))
        var loud = good
        loud[0, 0].level = 100
        XCTAssertFalse(loud.isValid(for: profile))
    }

    func testMissingSettingsGetTheirDefaults() throws {
        let send = try JSONDecoder().decode(MixerSetup.Send.self, from: Data("{\"level\":-5}".utf8))
        XCTAssertEqual(send, .init(level: -5))
    }

    func testAddingStripsUntilTheMixerIsFull() {
        var setup = MixerSetup.standard(for: .scarlett18i8)
        XCTAssertEqual(setup.addStrip(.spdif1, isStereo: false), 8)
        XCTAssertEqual(setup.addStrip(.daw3, isStereo: true), 10)
        XCTAssertEqual(setup.addStrip(.spdif2, isStereo: false), 9)   // beside the other single one
        XCTAssertEqual(setup.addStrip(.adat1, isStereo: true), 12)
        XCTAssertEqual(setup.addStrip(.adat3, isStereo: false), 14)
        XCTAssertNil(setup.addStrip(.adat5, isStereo: true))          // only one channel left
        XCTAssertEqual(setup.addStrip(.adat5, isStereo: false), 15)
        XCTAssertNil(setup.addStrip(.adat6, isStereo: false))
        XCTAssertTrue(setup.isValid(for: .scarlett18i8))
        XCTAssertEqual(setup.usedStrips, Array(0..<8) + [8, 9, 12, 14, 15, 16, 10])
    }

    func testANewStripHasNothingOfAnOlderOne() {
        var setup = MixerSetup.standard(for: .scarlett18i8)
        setup.channels[16].name = "Mac"
        setup[16, 0].level = -20
        setup[16, 0].isSoloed = true
        setup.removeStrip(17)
        XCTAssertFalse(setup.hasSolo(inMix: 0))
        XCTAssertFalse(setup.isLinked(16))
        for channel in 8..<16 { setup.setStripSource(SignalSource.kinds[2].sources[channel - 8], channel: channel) }
        XCTAssertEqual(setup.addStrip(.daw1, isStereo: true), 16)
        XCTAssertEqual(setup, {
            var full = MixerSetup.standard(for: .scarlett18i8)
            for channel in 8..<16 { full.setStripSource(SignalSource.kinds[2].sources[channel - 8], channel: channel) }
            return full
        }())
    }

    func testLinkingBesideAFreeChannelCompletesThePair() {
        for removed in [2, 3] {
            var setup = MixerSetup.standard(for: .scarlett18i8)
            let used = 5 - removed
            setup.removeStrip(removed)
            setup.channels[used].name = "Synth"
            setup.channels[used].color = 3
            setup[used, 0].level = -9
            setup.link(channel: used)
            XCTAssertEqual(setup.sources(ofStrip: 2), [.analog3, .analog4])
            XCTAssertEqual(setup.channels[2].name, "Synth")
            XCTAssertEqual(setup.channels[2].color, 3)
            XCTAssertEqual(setup[2, 0].level, -9)
            XCTAssertEqual(setup.channels[3].name, "")
        }
    }

    func testLinkingNeedsTheOtherSourceOfThePair() {
        var setup = MixerSetup.standard(for: .scarlett18i8)
        setup.removeStrip(2)
        setup.setStripSource(.analog3, channel: 8)
        XCTAssertFalse(setup.canLink(3))
        let before = setup
        setup.link(channel: 3)
        XCTAssertEqual(setup, before)
        XCTAssertTrue(setup.canLink(0) && setup.canLink(17))
    }
}
