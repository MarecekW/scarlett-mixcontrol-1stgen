import SwiftUI

/// Turned by dragging up and down, like the faders: pan, balance and width.
struct Knob: View {
    @Binding var value: Double
    let range: ClosedRange<Double>
    /// Where a reset goes.  It catches a little, so it's easy to find.
    let home: Double
    /// Under the knob while it's at home; the value while it isn't.
    let caption: String
    let text: (Double) -> String
    let label: String
    let editing: (Bool) -> Void

    private var span: Double { range.upperBound - range.lowerBound }

    var body: some View {
        VStack(spacing: 1) {
            dial.frame(width: 26, height: 26)
            Text(value == home ? caption : text(value)).font(.system(size: 8, weight: .medium))
                .foregroundStyle((value == home ? Palette.scaleText : Palette.text).color)
                .fixedSize().frame(height: 10)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .modifier(Adjustable(
            position: Binding { position(of: value) } set: {
                let new = range.lowerBound + $0 * span
                set(abs(new - home) < span * 0.02 ? home : new)
            },
            axis: .vertical, length: 110, label: label, valueText: text(value),
            step: { direction, isFine in set(value + direction * (isFine ? 0.01 : 0.05)) },
            reset: { value = home }, editing: editing))
    }

    private var dial: some View {
        let position = self.position(of: value), zero = self.position(of: 0)
        return ZStack {
            arc(0, 1, Palette.well)
            arc(min(zero, position), max(zero, position), Palette.lit)
            Circle().fill(LinearGradient(colors: [RGB(0x9e9e9e).color, RGB(0x5c5c5c).color], startPoint: .top, endPoint: .bottom))
                .padding(4).shadow(color: .black.opacity(0.5), radius: 1, y: 1)
            Capsule().fill(.white).frame(width: 2, height: 7).offset(y: -5)
                .rotationEffect(.degrees((position - 0.5) * 270))
        }
    }

    /// Part of the ring, which leaves a quarter open at the bottom.
    private func arc(_ start: Double, _ end: Double, _ color: RGB) -> some View {
        // A little longer than nothing, or it wouldn't show as a dot.
        Circle().trim(from: start * 0.75, to: end * 0.75 + 0.001)
            .stroke(color.color, style: StrokeStyle(lineWidth: 3, lineCap: .round))
            .rotationEffect(.degrees(135))
    }

    /// 0…1 along the ring.
    private func position(of value: Double) -> Double { (value - range.lowerBound) / span }

    private func set(_ new: Double) {
        value = min(max((new * 100).rounded() / 100, range.lowerBound), range.upperBound)
    }
}

extension Knob {
    /// Pan of a channel, or balance of a stereo pair.
    static func pan(_ pan: Binding<Double>, isStereo: Bool, name: String, editing: @escaping (Bool) -> Void) -> Knob {
        Knob(value: pan, range: -1...1, home: 0, caption: isStereo ? "BAL" : "PAN", text: LevelText.pan,
             label: "\(name) \(isStereo ? "balance" : "pan")", editing: editing)
    }

    /// From mono to full stereo.
    static func width(_ width: Binding<Double>, name: String, editing: @escaping (Bool) -> Void) -> Knob {
        Knob(value: width, range: 0...1, home: 1, caption: "WIDTH", text: { $0 == 0 ? "Mono" : "\(Int(($0 * 100).rounded())) %" },
             label: "\(name) stereo width", editing: editing)
    }
}
