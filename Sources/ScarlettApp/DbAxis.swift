import SwiftUI

/// The dB axis of the menu bar panel's sliders.  Goes away with the old
/// panel in phase 6; `LevelScale` replaces it.
struct DbAxis {
    /// Scale breakpoints, top to bottom.  The first is the axis' top value.
    let breakpoints: [Double]

    /// Output attenuation (Monitor, Phones, line outs): 0 dB at the top.
    static let attenuation = DbAxis(breakpoints: Self.levels)

    /// The bottom of every axis: the device treats -128 dB as off.
    static let off: Double = -128
    /// Quietest level meters and peak readouts show; below it is the
    /// device's noise floor (shown as -∞).
    static let meterFloor: Double = -60
    /// Peaks at or above this count as a clip: 0.999 of full scale, the
    /// threshold Focusrite's MixControl uses.  The device's meters top out
    /// at full scale, so a level can reach 0 dBFS but never read above it.
    static let clip: Double = 20 * log10(0.999)

    private static let levels: [Double] = [0, -6, -12, -18, -24, -30, -36, -48, -60, off]
    /// Relative height of the segment below breakpoint `db`: full steps
    /// down to -30 dB, a little over half a step for each in the tail, and
    /// a short last step from -60 dB to off.
    private static func weight(below db: Double) -> Double {
        if db > -30 { return 1 }
        if db > -60 { return 0.55 }
        return 0.28
    }

    static let inset: CGFloat = 7

    var top: Double { breakpoints.first ?? 0 }
    var bottom: Double { breakpoints.last ?? Self.off }

    /// Readout for a fader level: "-7.0", "+3.0", or "-∞" at the bottom.
    static func format(_ db: Double) -> String {
        if db <= off { return "−∞" }
        let tenths = (db * 10).rounded() / 10
        if tenths == 0 { return "0.0" }   // not "-0.0"
        return String(format: tenths > 0 ? "+%.1f" : "%.1f", tenths)
    }

    /// Readout for a max peak: "-12.3", "CLIP" at full scale, or "-∞"
    /// below the meter floor.
    static func formatPeak(_ db: Double) -> String {
        if db >= clip { return "CLIP" }
        return db.isFinite && db > meterFloor ? String(format: "%.1f", db) : "−∞"
    }

    /// Position of `db` from the bottom of the axis, 0...1.
    private func fraction(_ db: Double) -> Double {
        let value = db.isFinite ? min(max(db, bottom), top) : bottom
        var below = 0.0, total = 0.0
        for (upper, lower) in zip(breakpoints, breakpoints.dropFirst()) {
            let w = Self.weight(below: upper)
            total += w
            if value >= upper { below += w }
            else if value > lower { below += w * (value - lower) / (upper - lower) }
        }
        return total > 0 ? below / total : 0
    }

    /// Vertical position of `db` in a column of `height`, from the top.
    func y(_ db: Double, height: CGFloat) -> CGFloat {
        Self.inset + (height - 2 * Self.inset) * CGFloat(1 - fraction(db))
    }

    /// Inverse of `y(_:height:)`, clamped to the axis.
    func db(atY y: CGFloat, height: CGFloat) -> Double {
        let target = 1 - Double((y - Self.inset) / (height - 2 * Self.inset))
        // Snap the ends, so the bottom is exactly `off` (mute) and the top
        // exactly the axis' maximum.
        if target <= 0 { return bottom }
        if target >= 1 { return top }
        // `fraction` is monotonic, so bisect rather than invert by hand.
        var lo = bottom, hi = top
        for _ in 0..<40 {
            let mid = (lo + hi) / 2
            if fraction(mid) < target { lo = mid } else { hi = mid }
        }
        return (lo + hi) / 2
    }
}
