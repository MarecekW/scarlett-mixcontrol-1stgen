import XCTest
@testable import ScarlettCore

/// The same numbers on every run, so a failure can be repeated.
private struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64 = 1
    mutating func next() -> UInt64 {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return state ^ (state >> 33)
    }
}

final class LegacyMixerTests: XCTestCase {
    private func legacy(_ profile: DeviceProfile, sources: [SignalSource]? = nil) -> LegacyMixer {
        let pairs = profile.stereoPairCount
        return LegacyMixer(
            levels: Array(repeating: Array(repeating: 0, count: pairs), count: 18),
            pans: Array(repeating: Array(repeating: 0, count: pairs), count: 18),
            mutes: Array(repeating: false, count: 18), solos: Array(repeating: false, count: 18),
            sources: (sources ?? profile.standardMixerSources).map(\.rawValue),
            names: Array(repeating: "", count: 18), linkedLefts: [], routes: nil)
    }

    /// The gain bytes the old app sent, written out the way it computed them.
    private func oldBytes(_ m: LegacyMixer, _ ch: Int, _ bus: Int) -> [UInt8] {
        if m.mutes[ch] || (m.solos.contains(true) && !m.solos[ch]) { return gainBytes(db: -128) }
        let pan = max(-1, min(1, m.pans[ch][bus / 2]))
        let factor = bus % 2 == 0 ? (pan <= 0 ? 1 : 1 - pan) : (pan >= 0 ? 1 : 1 + pan)
        return gainBytes(db: factor <= 0.0001 ? -128 : m.levels[ch][bus / 2] + 20 * log10(factor))
    }

    private func assertSameBytes(_ old: LegacyMixer, _ profile: DeviceProfile, unlinked: [Int] = [],
                                 line: UInt = #line) throws {
        let new = try XCTUnwrap(old.converted(for: profile), line: line)
        XCTAssertEqual(new.unlinked, unlinked, line: line)
        XCTAssertTrue(new.setup.isValid(for: profile), line: line)
        let image = new.setup.image(for: profile)
        for ch in 0..<18 {
            for bus in 0..<profile.mixBusCount {
                XCTAssertEqual(image[.gain(channel: ch, bus: bus)], oldBytes(old, ch, bus),
                               "\(profile.modelName) channel \(ch) bus \(bus)", line: line)
            }
        }
    }

    func testEveryModelSendsTheSameBytesAsBefore() throws {
        var random = SeededGenerator()
        for profile in DeviceProfile.all {
            for _ in 0..<20 {
                var old = legacy(profile)
                for ch in 0..<18 {
                    for pair in 0..<profile.stereoPairCount {
                        old.levels[ch][pair] = Double.random(in: -60...6, using: &random)
                        old.pans[ch][pair] = Double.random(in: -1...1, using: &random)
                    }
                    old.mutes[ch] = Bool.random(using: &random)
                }
                old.solos[3] = Bool.random(using: &random)
                if profile.reservedDawReturn {
                    // The old app forced these on every connect.
                    old.pans[14] = old.pans[14].map { _ in -1 }
                    old.pans[15] = old.pans[15].map { _ in 1 }
                    old.mutes[15] = old.mutes[14]
                }
                try assertSameBytes(old, profile)
            }
        }
    }

    func testALinkedPairStaysOneStripWithTheSameBytes() throws {
        var old = legacy(.scarlett18i8)
        old.linkedLefts = [4]
        old.pans[4] = [-1, -1, -1, -1]
        old.pans[5] = [1, 1, 1, 1]
        old.levels[4] = [6, 0, -20, -128]
        old.levels[5] = [6, -7, 0, -128]
        old.mutes[0] = true
        try assertSameBytes(old, .scarlett18i8)
        let setup = try XCTUnwrap(old.converted(for: .scarlett18i8)).setup
        XCTAssertTrue(setup.isLinked(5))
        XCTAssertEqual(setup[4, 0].level, 6)
        XCTAssertEqual(setup[4, 0].pan, 0)
    }

    func testAPairOneStripCannotShowBecomesTwoChannels() throws {
        var old = legacy(.scarlett18i8)
        old.linkedLefts = [2]
        old.levels[2] = [6, 6, 6, 6]
        old.levels[3] = [6, 6, 6, 6]
        old.pans[2] = [-1, -0.2, -1, -1]
        old.pans[3] = [1, 0.2, 1, 1]
        try assertSameBytes(old, .scarlett18i8, unlinked: [2])
        old.pans[2] = [-1, -1, -1, -1]
        old.pans[3] = [1, 1, 1, 1]
        old.mutes[3] = true
        try assertSameBytes(old, .scarlett18i8, unlinked: [2])
    }

    func testCompactModelsGetTheDawReturnTheOldAppAdded() throws {
        var old = legacy(.scarlett8i6, sources: [.daw1, .daw2] + Array(repeating: .off, count: 16))
        old.routes = [0: MixBus.m1.rawValue, 99: 0]
        let setup = try XCTUnwrap(old.converted(for: .scarlett8i6)).setup
        XCTAssertEqual(setup.channels.map(\.source),
                       Array(repeating: .off, count: 14) + [.daw1, .daw2, .off, .off])
        XCTAssertTrue(setup.isLinked(14))
        XCTAssertEqual(setup.outputs, [0: .m1])
        XCTAssertEqual(setup.gain(channel: 14, bus: 0), 0)
        XCTAssertEqual(setup.gain(channel: 14, bus: 1), -128)
    }

    func testWithoutSavedRoutesEveryOutputIsUnknown() throws {
        XCTAssertTrue(try XCTUnwrap(legacy(.scarlett18i8).converted(for: .scarlett18i8)).setup.outputs.isEmpty)
    }

    func testDuplicateSourcesKeepTheFirstChannel() throws {
        var old = legacy(.scarlett18i8)
        old.sources[9] = SignalSource.analog1.rawValue
        let setup = try XCTUnwrap(old.converted(for: .scarlett18i8)).setup
        XCTAssertEqual(setup.channels[0].source, .analog1)
        XCTAssertEqual(setup.channels[9].source, .off)
    }

    func testAMixOfAnotherModelIsRefused() {
        XCTAssertNil(legacy(.scarlett18i8).converted(for: .scarlett8i6))
    }

    func testStandardSetups() {
        for profile in DeviceProfile.all {
            let setup = MixerSetup.standard(for: profile)
            XCTAssertTrue(setup.isValid(for: profile), profile.modelName)
            XCTAssertEqual(setup.channels.count, 18)
            XCTAssertEqual(setup.outputs.count, profile.physicalOutputs.count)
            let daw = setup.channels.firstIndex { $0.source == .daw1 }!
            XCTAssertTrue(setup.isLinked(daw), profile.modelName)
            XCTAssertEqual(setup.channels[daw + 1].source, .daw2)
        }
        XCTAssertEqual(MixerSetup.standard(for: .scarlett18i8).outputs,
                       [0: .m1, 1: .m2, 2: .m1, 3: .m2, 4: .m1, 5: .m2, 6: .off, 7: .off])
        XCTAssertEqual(MixerSetup.standard(for: .scarlett8i6).outputs[0], .daw1)
    }
}
