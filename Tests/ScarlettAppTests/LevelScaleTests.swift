import XCTest
import ScarlettCore
@testable import ScarlettApp

final class LevelScaleTests: XCTestCase {
    func testPositionsAndLevelsAgree() {
        for scale in [LevelScale.channel, .output] {
            for tenths in stride(from: -600, through: Int(scale.maxDb * 10), by: 1) {
                let db = Double(tenths) / 10
                XCTAssertEqual(scale.db(at: scale.position(of: db)), db, accuracy: 0.001)
            }
            XCTAssertEqual(scale.db(at: 0), MixGain.floorDb)
            XCTAssertEqual(scale.position(of: -.infinity), 0)
            XCTAssertEqual(scale.db(at: 1), scale.maxDb)
        }
    }

    func testText() {
        XCTAssertEqual([3, 0, -0.04, -7.5, -128].map(LevelText.fader), ["+3.0", "0.0", "0.0", "−7.5", "−∞"])
        XCTAssertEqual([0, -12.3, -.infinity].map(LevelText.peak), ["CLIP", "−12.3", "−∞"])
        XCTAssertEqual(["-6", "−6,5", "+3 dB", "-inf", "−∞"].map(LevelText.parse), [-6, -6.5, 3, -128, -128])
        XCTAssertNil(LevelText.parse("loud"))
        XCTAssertNil(LevelText.parse(""))
        XCTAssertEqual([0, -0.5, 1].map(LevelText.pan), ["C", "L50", "R100"])
    }
}
