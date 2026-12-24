import AppKit
import SwiftUI

/// The bar of a meter: up at once, and down smoothly.  A plain view that
/// draws itself: through SwiftUI, each frame would lay out the whole window.
struct MeterBar: NSViewRepresentable {
    typealias Levels = (db: Double, peak: Double)

    let state: MixerState
    let scale: LevelScale
    let axis: Axis
    /// Kept free at the top and bottom.
    var inset = EdgeInsets()
    /// The level now, and the highest one if that's shown.
    let levels: () -> Levels

    func makeNSView(context: Context) -> MeterView {
        let view = MeterView(bar: self)
        state.meters.add(view)
        return view
    }

    func updateNSView(_ view: MeterView, context: Context) { view.bar = self }
}

final class MeterView: NSView {
    var bar: MeterBar { didSet { needsDisplay = true } }
    /// The falling level, and when it was there.
    private var falling = (db: -Double.infinity, time: 0.0)
    /// Seconds; tests have their own.
    var clock: () -> Double = CACurrentMediaTime

    /// dB a second, as for digital peak meters in IEC 60268-18.
    private static let fallRate = 20 / 1.7

    /// What's drawn, in points.
    private var drawn: (level: CGFloat, peak: CGFloat) = (0, 0)

    private static let well = NSColor(Palette.well.color), peak = NSColor(Palette.lit.color)
    private static let low = NSColor(Palette.meterLow.color), mid = NSColor(Palette.meterMid.color)
    private static let high = NSColor(Palette.meterHigh.color)

    init(bar: MeterBar) {
        self.bar = bar
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override var isFlipped: Bool { true }
    /// Clicks and tooltips belong to what's around it.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    /// For every reading.
    func refresh() {
        if looksDifferent { needsDisplay = true }
    }

    /// Down at once, when there's nothing to measure any more.
    func blank() {
        falling.db = -.infinity
        refresh()
    }

    var looksDifferent: Bool { lengths() != drawn }

    private var area: CGRect {
        CGRect(x: 0, y: bar.inset.top, width: bounds.width, height: max(0, bounds.height - bar.inset.top - bar.inset.bottom))
    }

    /// Of the bar and up to the peak, to half a point.
    private func lengths() -> (level: CGFloat, peak: CGFloat) {
        let levels = bar.levels(), now = clock()
        falling = (max(levels.db, falling.db - Self.fallRate * (now - falling.time)), now)
        let full = bar.axis == .vertical ? area.height : area.width
        func length(_ db: Double) -> CGFloat {
            // Below the scale is only an input's own noise, about −96 dB.
            db > LevelScale.lowest ? (bar.scale.position(of: db) * full * 2).rounded() / 2 : 0
        }
        return (length(falling.db), length(levels.peak))
    }

    override func draw(_ dirtyRect: NSRect) {
        let area = area, isVertical = bar.axis == .vertical, full = isVertical ? area.height : area.width
        func fill(_ color: NSColor, _ start: CGFloat, _ end: CGFloat) {
            guard end > start else { return }
            color.setFill()
            (isVertical ? CGRect(x: 0, y: area.maxY - end, width: area.width, height: end - start)
                        : CGRect(x: start, y: area.minY, width: end - start, height: area.height)).fill()
        }
        drawn = lengths()
        // Green to amber at −12 dB, red from −3.
        let amber = bar.scale.position(of: -12) * full, red = bar.scale.position(of: -3) * full
        fill(Self.well, 0, full)
        fill(Self.low, 0, min(drawn.level, amber))
        fill(Self.mid, amber, min(drawn.level, red))
        fill(Self.high, red, drawn.level)
        if drawn.peak > 0 {
            let end = min(full, drawn.peak + 0.5)
            fill(Self.peak, end - 1, end)
        }
    }
}
