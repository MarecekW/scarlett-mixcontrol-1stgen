import XCTest
import ScarlettCore
@testable import ScarlettApp

final class LevelScaleTests: XCTestCase {
    func testPositionsAndLevelsAgree() {
        for scale in [LevelScale.channel, .output] {
            for db in stride(from: -60, through: scale.maxDb, by: scale.resolution) {
                XCTAssertEqual(scale.db(at: scale.position(of: db)), db, accuracy: 0.001)
            }
            XCTAssertEqual(scale.db(at: 0), MixGain.floorDb)
            XCTAssertEqual(scale.position(of: -.infinity), 0)
            XCTAssertEqual(scale.db(at: 1), scale.maxDb)
        }
    }

    func testStepsReachOffAndComeBack() {
        let off = MixGain.floorDb, scale = LevelScale.channel
        XCTAssertEqual([-59, -60, off].map { scale.stepped($0, -1) }, [-60, off, off])
        XCTAssertEqual([off, -60, 6].map { scale.stepped($0, 1) }, [-60, -59, 6])
        XCTAssertEqual(scale.stepped(-6, 1, isFine: true), -5)   // the matrix only takes whole dB
        XCTAssertEqual(LevelScale.output.stepped(-6, 1, isFine: true), -5.9)
    }

    func testText() {
        XCTAssertEqual([3, 0, -0.04, -7.5, -128].map(LevelText.fader), ["+3.0", "0.0", "0.0", "−7.5", "−∞"])
        XCTAssertEqual([-12.3, -95, -.infinity].map(LevelText.fader), ["−12.3", "−∞", "−∞"])
        XCTAssertEqual(["-6", "−6,5", "+3 dB", "-inf", "−∞"].map(LevelText.parse), [-6, -6.5, 3, -128, -128])
        XCTAssertNil(LevelText.parse("loud"))
        XCTAssertNil(LevelText.parse(""))
        XCTAssertEqual([0, -0.5, 1].map(LevelText.pan), ["C", "L50", "R100"])
    }
}
