import SwiftUI

/// A slider that's moved like the faders: pan, balance and width.
struct SmallSlider: View {
    @Binding var value: Double
    let range: ClosedRange<Double>
    /// Where a reset goes.  It catches a little, so it's easy to find.
    let home: Double
    /// Shown while it's anywhere else.
    let text: (Double) -> String
    let label: String
    let editing: (Bool) -> Void

    private var span: Double { range.upperBound - range.lowerBound }
    private var position: Double { (value - range.lowerBound) / span }

    private static let capWidth: CGFloat = 7

    var body: some View {
        GeometryReader { geometry in
            let travel = geometry.size.width - Self.capWidth
            ZStack(alignment: .topLeading) {
                Capsule().fill(Palette.well.color).frame(height: 3).offset(y: 8)
                if value != home {
                    // On the side the cap isn't.
                    Text(text(value)).font(.system(size: 9)).foregroundStyle(Palette.text.color)
                        .padding(.horizontal, 2)
                        .frame(maxWidth: .infinity, alignment: position < 0.5 ? .trailing : .leading)
                        .offset(y: -3)
                }
                RoundedRectangle(cornerRadius: 2)
                    .fill(LinearGradient(colors: [RGB(0x8d9298).color, RGB(0xc9cdd1).color, RGB(0x858a90).color],
                                         startPoint: .leading, endPoint: .trailing))
                    .frame(width: Self.capWidth, height: 15)
                    .shadow(color: .black.opacity(0.6), radius: 1, y: 1)
                    .offset(x: travel * position, y: 2)
            }
            .modifier(Adjustable(
                position: Binding { position } set: {
                    let new = range.lowerBound + $0 * span
                    set(abs(new - home) < span * 0.02 ? home : new)
                },
                axis: .horizontal, length: travel, label: label, valueText: text(value),
                step: { direction, isFine in set(value + direction * (isFine ? 0.01 : 0.05)) },
                reset: { value = home }, editing: editing))
        }
        .frame(height: 17)
    }

    private func set(_ new: Double) {
        value = min(max((new * 100).rounded() / 100, range.lowerBound), range.upperBound)
    }
}

extension SmallSlider {
    /// Pan of a channel, or balance of a stereo pair.
    static func pan(_ pan: Binding<Double>, label: String, editing: @escaping (Bool) -> Void) -> SmallSlider {
        SmallSlider(value: pan, range: -1...1, home: 0, text: LevelText.pan, label: label, editing: editing)
    }

    /// From mono to full stereo.
    static func width(_ width: Binding<Double>, label: String, editing: @escaping (Bool) -> Void) -> SmallSlider {
        SmallSlider(value: width, range: 0...1, home: 1, text: { "\(Int(($0 * 100).rounded())) %" }, label: label, editing: editing)
    }
}
