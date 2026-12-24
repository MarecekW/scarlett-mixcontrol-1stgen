import XCTest
@testable import ScarlettCore

final class QuickRoutingTests: XCTestCase {
    private func outputs(_ routing: QuickRouting, _ profile: DeviceProfile, splitting pair: Int? = nil) -> [MixBus?] {
        var setup = MixerSetup.standard(for: profile)
        if let pair { setup.splitMix(pair: pair) }
        setup.route(routing, profile: profile)
        return profile.physicalOutputs.map { setup.outputs[$0.wValue] }
    }

    func testEachMix() {
        XCTAssertEqual(outputs(.eachMix, .scarlett18i8), [.m1, .m2, .m3, .m4, .m5, .m6, .m7, .m8])
        // A mono mix goes to both sides, and the rest move up.
        XCTAssertEqual(outputs(.eachMix, .scarlett8i6, splitting: 0), [.m1, .m1, .m2, .m2, .m3, .m4])
        XCTAssertEqual(outputs(.eachMix, .scarlett18i20).suffix(12), Array(repeating: .off, count: 12))
    }

    func testMainMix() {
        XCTAssertEqual(outputs(.mainMix, .scarlett8i6), [.m1, .m2, .m1, .m2, .m1, .m2])
    }

    func testPlaybackMatchesOutputNumbers() {
        for profile in DeviceProfile.supported {
            for (index, source) in outputs(.playback, profile).enumerated() {
                XCTAssertEqual(source?.displayName, "DAW \(index + 1)", profile.modelName)
            }
        }
    }

    /// `route` and "Out 1+2" count on it.
    func testOutputsComeInPairs() {
        for profile in DeviceProfile.supported {
            for (index, output) in profile.physicalOutputs.enumerated() {
                XCTAssertEqual(output.wValue, UInt16(index))
                XCTAssertEqual(output.isLeft, index.isMultiple(of: 2))
            }
        }
    }

    func testJoiningSidesThatWereApart() {
        var setup = MixerSetup.standard(for: .scarlett18i8)
        func joined(_ left: MixBus?, _ right: MixBus?) -> RouteChoice { setup.joined(.split(left: left, right: right)) }
        XCTAssertEqual(joined(.m4, .analog1), .stereoMix(1))
        XCTAssertEqual(joined(.daw2, .off), .sources(.init(left: .daw1, right: .daw2)))
        // Never silence a side that plays, or decide about an unknown pair.
        XCTAssertEqual(joined(nil, .m2), .stereoMix(0))
        XCTAssertEqual(joined(.off, .m2), .stereoMix(0))
        XCTAssertEqual(joined(nil, .off), .split(left: nil, right: .off))
        setup.splitMix(pair: 1)
        XCTAssertEqual(joined(.m4, .m1), .monoMix(3))
    }

    func testTheStripASourceComesInOn() {
        let setup = MixerSetup.standard(for: .scarlett18i8)
        XCTAssertEqual(setup.strip(with: .analog3), 2)
        XCTAssertEqual(setup.strip(with: .daw2), 16)
        XCTAssertNil(setup.strip(with: .adat1))
        XCTAssertNil(setup.strip(with: .off))
    }
}
