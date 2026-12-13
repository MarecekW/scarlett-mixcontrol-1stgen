import XCTest
@testable import ScarlettCore

final class LinkInferenceTests: XCTestCase {
    private let off = -128.0

    /// 4 channels × 6 buses (3 mix pairs), everything silent.
    private func silentGains() -> [[Double]] {
        Array(repeating: Array(repeating: off, count: 6), count: 4)
    }

    /// Channels 0/1 hard L/R on every mix pair: left level `l`, right `r`.
    private func hardPanned(_ l: Double, _ r: Double) -> [[Double]] {
        var g = silentGains()
        for pair in 0..<3 { g[0][pair * 2] = l; g[1][pair * 2 + 1] = r }
        return g
    }

    private let allSources = [true, true, true, true]

    func testHardPannedPairAtEqualLevelIsLinked() {
        XCTAssertEqual(LinkInference.linkedPairs(gains: hardPanned(0, 0), hasSource: allSources), [0])
    }

    func testOneDbApartStillCountsAsLinked() {
        XCTAssertEqual(LinkInference.linkedPairs(gains: hardPanned(-10, -11), hasSource: allSources), [0])
        XCTAssertEqual(LinkInference.linkedPairs(gains: hardPanned(-10, -12), hasSource: allSources), [])
    }

    func testVeryLowLinkedFaderIsStillRecognised() {
        XCTAssertEqual(LinkInference.linkedPairs(gains: hardPanned(-100, -100), hasSource: allSources), [0])
    }

    func testAllSilentIsNotLinked() {
        XCTAssertEqual(LinkInference.linkedPairs(gains: silentGains(), hasSource: allSources), [])
    }

    func testCentredPairIsNotLinked() {
        var g = silentGains()
        for pair in 0..<3 {
            g[0][pair * 2] = -3; g[0][pair * 2 + 1] = -3
            g[1][pair * 2] = -3; g[1][pair * 2 + 1] = -3
        }
        XCTAssertEqual(LinkInference.linkedPairs(gains: g, hasSource: allSources), [])
    }

    func testOneSideSilentOnOneMixIsNotLinked() {
        var g = hardPanned(0, 0)
        g[1][3] = off   // right channel missing on mix pair 2 while left plays
        XCTAssertEqual(LinkInference.linkedPairs(gains: g, hasSource: allSources), [])
    }

    func testMixPairsWhereBothAreSilentAreSkipped() {
        var g = hardPanned(0, 0)
        g[0][4] = off; g[1][5] = off   // pair muted on the third mix only
        XCTAssertEqual(LinkInference.linkedPairs(gains: g, hasSource: allSources), [0])
    }

    func testReversedPanIsNotLinked() {
        var g = silentGains()
        for pair in 0..<3 { g[0][pair * 2 + 1] = 0; g[1][pair * 2] = 0 }
        XCTAssertEqual(LinkInference.linkedPairs(gains: g, hasSource: allSources), [])
    }

    func testNearHardPanWithCrossfeedIsNotLinked() {
        var g = hardPanned(0, 0)
        g[0][1] = -50   // left channel leaks into the right bus
        XCTAssertEqual(LinkInference.linkedPairs(gains: g, hasSource: allSources), [])
    }

    func testEightBusesAndSecondPair() {
        // 4 channels × 8 buses; channels 2/3 linked, 0/1 silent.
        var g = Array(repeating: Array(repeating: off, count: 8), count: 4)
        for pair in 0..<4 { g[2][pair * 2] = -6; g[3][pair * 2 + 1] = -6 }
        XCTAssertEqual(LinkInference.linkedPairs(gains: g, hasSource: allSources), [2])
    }

    func testPairWithAnOffSourceIsNotLinked() {
        XCTAssertEqual(LinkInference.linkedPairs(gains: hardPanned(0, 0), hasSource: [true, false, true, true]), [])
    }
}
