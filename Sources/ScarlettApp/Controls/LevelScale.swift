import Foundation
import ScarlettCore

/// Where levels sit on a fader, its scale and its meter, which share one so
/// that they line up.
struct LevelScale: Equatable {
    private struct Point: Equatable { let db, position: Double }
    private let points: [Point]
    /// Levels with a number beside the fader.
    let marks: [Double]
    /// Lower than this, steps go to off.
    static let lowest = -60.0

    private init(_ points: [(Double, Double)], marks: [Double]) {
        self.points = points.map { Point(db: $0.0, position: $0.1) }
        self.marks = marks
    }

    /// Channels: up to +6 dB.
    static let channel = LevelScale([(6, 1), (0, 0.84), (-6, 0.7), (-12, 0.57), (-18, 0.45), (-24, 0.35),
                                     (-36, 0.19), (-48, 0.09), (-60, 0.03), (MixGain.floorDb, 0)],
                                    marks: [6, 0, -6, -12, -18, -24, -36, -60])
    /// Outputs: 0 dB at the top.
    static let output = LevelScale([(0, 1), (-6, 0.84), (-12, 0.69), (-18, 0.55), (-24, 0.42), (-36, 0.23),
                                    (-48, 0.1), (-60, 0.03), (MixGain.floorDb, 0)],
                                   marks: [0, -6, -12, -18, -24, -36, -60])

    var maxDb: Double { points[0].db }

    /// 0 (off) … 1 (top).
    func position(of db: Double) -> Double {
        guard db < maxDb else { return 1 }
        for (upper, lower) in zip(points, points.dropFirst()) where db >= lower.db {
            return lower.position + (db - lower.db) / (upper.db - lower.db) * (upper.position - lower.position)
        }
        return 0
    }

    /// To a tenth of a dB.
    func db(at position: Double) -> Double {
        guard position > 0 else { return MixGain.floorDb }
        guard position < 1 else { return maxDb }
        for (upper, lower) in zip(points, points.dropFirst()) where position >= lower.position {
            let db = lower.db + (position - lower.position) / (upper.position - lower.position) * (upper.db - lower.db)
            return clamped(db)
        }
        return MixGain.floorDb
    }

    /// Within the scale, to a tenth of a dB.
    func clamped(_ db: Double) -> Double {
        return min(max((db * 10).rounded() / 10, MixGain.floorDb), maxDb)
    }

    /// One step up (1) or down (-1): 1 dB, or 0.1.  Goes
    /// between the lowest mark and off in one.
    func stepped(_ db: Double, _ direction: Double, isFine: Bool = false) -> Double {
        if db < Self.lowest { return direction > 0 ? Self.lowest : MixGain.floorDb }
        let new = clamped(db + direction * (isFine ? 0.1 : 1))
        return new < Self.lowest ? MixGain.floorDb : new
    }

    /// The next of `count` even steps along the scale, up (1) or down (-1), as
    /// the Mac's volume keys take them.
    func stepped(_ db: Double, _ direction: Double, of count: Double) -> Double {
        // Levels are rounded, so within a tenth of a step is on it.
        let step = position(of: db) * count
        let next = direction > 0 ? (step + 0.1).rounded(.down) + 1 : (step - 0.1).rounded(.up) - 1
        let new = self.db(at: next / count)
        guard new < Self.lowest else { return new }
        return direction > 0 ? stepped(new, 1, of: count) : MixGain.floorDb
    }
}

/// Levels as text.
enum LevelText {
    /// Peaks at full scale count as clipped: 0.999, as in Focusrite's app.
    static let clip = 20 * log10(0.999)

    /// "+3.0", "0.0", "−7.5", or "−∞" for off and anything in the noise floor.
    static func fader(_ db: Double) -> String {
        guard db >= -90 else { return "−∞" }
        let tenths = (db * 10).rounded() / 10
        return (tenths > 0 ? "+" : tenths < 0 ? "−" : "") + String(format: "%.1f", abs(tenths))
    }

    /// A typed level: "-6", "−6,5", "+3 dB", "-inf".  nil if it isn't one.
    static func parse(_ text: String) -> Double? {
        let text = text.lowercased()
            .replacingOccurrences(of: "−", with: "-")
            .replacingOccurrences(of: ",", with: ".")
            .replacingOccurrences(of: "db", with: "")
            .trimmingCharacters(in: .whitespaces)
        if ["-inf", "inf", "-∞", "∞", "off"].contains(text) { return MixGain.floorDb }
        return Double(text).flatMap { $0.isFinite ? $0 : nil }
    }

    /// "C", "L50", "R100"
    static func pan(_ pan: Double) -> String {
        let percent = Int((abs(pan) * 100).rounded())
        return percent == 0 ? "C" : (pan < 0 ? "L" : "R") + "\(percent)"
    }
}
