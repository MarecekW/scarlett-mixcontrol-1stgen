import AppKit
import SwiftUI

/// The bar of a meter: up at once, and down smoothly.  A plain view that
/// updates itself: through SwiftUI, each reading would lay out the whole window.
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

/// Made of layers that only change their size, which is up to the graphics
/// chip: drawing every meter 30 times a second takes several times the CPU.
final class MeterView: NSView {
    var bar: MeterBar { didSet { needsLayout = true } }
    /// The falling level, and when it was there.
    private var falling = (db: -Double.infinity, time: 0.0)
    /// Seconds; tests have their own.
    var clock: () -> Double = CACurrentMediaTime

    /// dB a second, as for digital peak meters in IEC 60268-18.
    private static let fallRate = 20 / 1.7

    private let well = CALayer(), peakLine = CALayer()
    /// Shows as much of the colours as the level.
    private let lit = CALayer()
    private let low = CALayer(), mid = CALayer(), high = CALayer()

    init(bar: MeterBar) {
        self.bar = bar
        super.init(frame: .zero)
        wantsLayer = true
        for (layer, color) in [(well, Palette.well), (low, Palette.meterLow), (mid, Palette.meterMid),
                               (high, Palette.meterHigh), (peakLine, Palette.lit)] {
            layer.backgroundColor = NSColor(color.color).cgColor
        }
        // They jump to their size, together with everything else on screen.
        for layer in [well, lit, low, mid, high, peakLine] {
            layer.actions = ["bounds": NSNull(), "position": NSNull()]
        }
        lit.masksToBounds = true
        lit.sublayers = [low, mid, high]
        layer?.sublayers = [well, lit, peakLine]
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    /// Clicks and tooltips belong to what's around it.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    private var length: CGFloat {
        bar.axis == .vertical ? max(0, bounds.height - bar.inset.top - bar.inset.bottom) : bounds.width
    }

    /// A part of the bar, from its low end.
    private func part(_ start: CGFloat, _ end: CGFloat) -> CGRect {
        bar.axis == .vertical ? CGRect(x: 0, y: start, width: bounds.width, height: end - start)
                              : CGRect(x: start, y: 0, width: end - start, height: bounds.height)
    }

    override func layout() {
        super.layout()
        // Green to amber at −12 dB, red from −3.
        let amber = bar.scale.position(of: -12) * length, red = bar.scale.position(of: -3) * length
        (low.frame, mid.frame, high.frame) = (part(0, amber), part(amber, red), part(red, length))
        well.frame = part(0, length).offsetBy(dx: 0, dy: bar.inset.bottom)
        refresh()
    }

    /// For every reading.
    func refresh() {
        let levels = bar.levels(), now = clock(), full = length
        falling = (max(levels.db, falling.db - Self.fallRate * (now - falling.time)), now)
        /// To half a point.
        func position(_ db: Double) -> CGFloat {
            // Below the scale is only an input's own noise, about −96 dB.
            db > LevelScale.lowest ? (bar.scale.position(of: db) * full * 2).rounded() / 2 : 0
        }
        let peak = position(levels.peak), end = min(full, peak + 0.5)
        let level = part(0, position(falling.db)).offsetBy(dx: 0, dy: bar.inset.bottom)
        if lit.frame != level { lit.frame = level }
        let line = peak > 0 ? part(end - 1, end).offsetBy(dx: 0, dy: bar.inset.bottom) : .zero
        if peakLine.frame != line { peakLine.frame = line }
    }

    /// Down at once, when there's nothing to measure any more.
    func blank() {
        falling.db = -.infinity
        refresh()
    }
}
