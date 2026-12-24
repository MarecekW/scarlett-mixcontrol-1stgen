import AppKit
import SwiftUI
import XCTest
import ScarlettTestSupport
@testable import ScarlettApp

@MainActor
final class MeterTests: XCTestCase {
    private var levels: MeterBar.Levels = (-.infinity, -.infinity)
    private var timesRead = 0
    private var time = 0.0

    private func meter() -> (MixerState, MeterView) {
        let state = TestRig(.scarlett18i8, reads: .zeroLevelsAndRouting).state
        let view = MeterView(bar: MeterBar(state: state, scale: .output, axis: .vertical) {
            self.timesRead += 1
            return self.levels
        })
        view.clock = { self.time }
        view.frame = CGRect(x: 0, y: 0, width: 6, height: 200)
        state.meters.add(view)
        return (state, view)
    }

    /// Height of the lit part after a reading, from the drawn pixels.
    private func litHeight(_ view: MeterView) throws -> Double {
        let image = try picture(view)
        let lit = (0..<image.pixelsHigh).filter { (image.colorAt(x: 2, y: $0)?.greenComponent ?? 0) > 0.2 }
        return Double(lit.count) * 200 / Double(image.pixelsHigh)
    }

    private func picture(_ view: MeterView) throws -> NSBitmapImageRep {
        view.refresh()
        let image = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: image)
        return image
    }

    func testGrowsFromTheBottom() throws {
        let (_, view) = meter()
        levels.db = -30
        let image = try picture(view)
        XCTAssertGreaterThan(try XCTUnwrap(image.colorAt(x: 2, y: image.pixelsHigh - 2)).greenComponent, 0.2)
        XCTAssertLessThan(try XCTUnwrap(image.colorAt(x: 2, y: 1)).greenComponent, 0.2)
    }

    func testAnotherSourceStartsEmpty() throws {
        let state = TestRig(.scarlett18i8, reads: .zeroLevelsAndRouting).state
        let host = NSHostingView(rootView: SourceListMeter(state: state, sources: [.daw1]))
        host.frame = CGRect(x: 0, y: 0, width: 100, height: 4)
        func meter() throws -> MeterView {
            host.layoutSubtreeIfNeeded()
            func find(_ view: NSView) -> MeterView? { view as? MeterView ?? view.subviews.lazy.compactMap(find).first }
            return try XCTUnwrap(find(host))
        }
        let first = try meter()
        host.rootView = SourceListMeter(state: state, sources: [.daw1])
        XCTAssertIdentical(try meter(), first)
        host.rootView = SourceListMeter(state: state, sources: [.daw2])
        XCTAssertNotIdentical(try meter(), first)
    }

    func testDrawsTheLevelOnItsScale() throws {
        let (_, view) = meter()
        XCTAssertEqual(try litHeight(view), 0)
        for db in [-60.5, -48, -20, -13] {
            levels.db = db
            XCTAssertEqual(try litHeight(view), db < -60 ? 0 : LevelScale.output.position(of: db) * 200, accuracy: 1.1)
        }
    }

    func testRisesAtOnceAndFallsSmoothly() throws {
        let (state, view) = meter()
        func height(of db: Double) -> Double { LevelScale.output.position(of: db) * 200 }
        levels.db = -10
        XCTAssertEqual(try litHeight(view), height(of: -10), accuracy: 1.1)
        levels.db = -40
        XCTAssertEqual(try litHeight(view), height(of: -10), accuracy: 1.1)
        time = 0.85
        XCTAssertEqual(try litHeight(view), height(of: -20), accuracy: 1.1)
        time = 1.7
        XCTAssertEqual(try litHeight(view), height(of: -30), accuracy: 1.1)
        time = 10
        XCTAssertEqual(try litHeight(view), height(of: -40), accuracy: 1.1)
        levels.db = -.infinity
        state.blankMeters()
        XCTAssertEqual(try litHeight(view), 0)
    }

    func testThePeakLineIsAsThickAtTheTop() throws {
        let (_, view) = meter()
        for db in [-6.0, 0] {
            levels.peak = db
            XCTAssertEqual(try litHeight(view), 1, accuracy: 0.01, "\(db) dB")
        }
    }

    func testMetersOnScreenGetTheReadings() {
        let state = TestRig(.scarlett18i8, reads: .zeroLevelsAndRouting).state
        let host = NSHostingView(rootView: LevelMeter(state: state, scale: .output) { (-20, -10) })
        host.frame = CGRect(x: 0, y: 0, width: 6, height: 200)
        host.layoutSubtreeIfNeeded()
        XCTAssertEqual(state.meters.allObjects.count, 1)
    }

    func testEveryReadingReachesTheMeter() {
        let (state, _) = meter()
        let before = timesRead
        state.show(.empty)
        XCTAssertEqual(timesRead, before + 1)
    }
}
