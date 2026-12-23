import XCTest
@testable import ScarlettCore

final class RouteChoiceTests: XCTestCase {
    private var setup = MixerSetup(profile: .scarlett18i20)

    func testEveryChoiceReadsBackAsItself() {
        setup.splitMix(pair: 1)
        let sources = SignalSource.stereoPairs(in: SignalSource.allCases).map(RouteChoice.sources)
        for choice in setup.mixChoices + sources + [.off] {
            XCTAssertEqual(setup.routeChoice(left: choice.sides.left, right: choice.sides.right), choice)
        }
        XCTAssertEqual(setup.mixChoices, [.stereoMix(0), .monoMix(2), .monoMix(3), .stereoMix(2), .stereoMix(3)])
    }

    func testAnythingElseIsSplit() {
        for (left, right) in [(MixBus.m2, MixBus.m1), (.m1, .m4), (.m3, .m3), (.daw2, .daw3), (.off, .m2)] {
            XCTAssertEqual(setup.routeChoice(left: left, right: right), .split(left: left, right: right))
        }
        XCTAssertEqual(setup.routeChoice(left: nil, right: .off), .split(left: nil, right: .off))
    }

    func testTitles() {
        XCTAssertEqual(setup.title(of: .stereoMix(0)), "Mix 1+2")
        XCTAssertEqual(setup.title(of: .split(left: .m2, right: .m1)), "Mix 1+2 R / Mix 1+2 L")
        XCTAssertEqual(setup.title(of: .split(left: nil, right: nil)), "Not set")
        setup.mixes[0].name = "Main"
        setup.splitMix(pair: 1)
        setup.mixes[3].name = "Click"
        XCTAssertEqual(setup.title(ofSide: .m2), "Main R")
        XCTAssertEqual(setup.title(of: .monoMix(2)), "Mix 3")
        XCTAssertEqual(setup.title(of: .monoMix(3)), "Click")
        XCTAssertEqual(setup.title(ofSide: .analog5), "Analog 5")
    }

    func testStripTitles() {
        var setup = MixerSetup.standard(for: .scarlett18i8)
        XCTAssertEqual([0, 8, 17].map(setup.title(ofChannel:)), ["Analog 1", "Ch 9", "DAW 1+2"])
        setup.setStripSource(.analog3, channel: 16)
        XCTAssertEqual(setup.sources(ofStrip: 17), [.analog3, .analog4])
        XCTAssertEqual(setup.channels[2...3].map(\.source), [.daw1, .daw2])   // swapped
        setup.channels[16].name = "Drums"
        XCTAssertEqual(setup.title(ofChannel: 17), "Drums")
    }
}
