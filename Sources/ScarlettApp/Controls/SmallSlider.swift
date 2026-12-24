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
    /// Drawn as a line that opens from the middle.
    var isTwoSided = false
    let editing: (Bool) -> Void

    private var span: Double { range.upperBound - range.lowerBound }
    private var position: Double { (value - range.lowerBound) / span }

    private static let capWidth: CGFloat = 7
    private static let endWidth: CGFloat = 3

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let travel = isTwoSided ? (width - Self.endWidth) / 2 : width - Self.capWidth
            ZStack(alignment: .topLeading) {
                Capsule().fill(Palette.well.color).frame(height: 3).offset(y: 8)
                if value != home {
                    // On the side the cap isn't.
                    Text(text(value)).font(.system(size: 9)).foregroundStyle(Palette.text.color)
                        .padding(.horizontal, 2)
                        .frame(maxWidth: .infinity, alignment: isTwoSided ? .center : position < 0.5 ? .trailing : .leading)
                        .offset(y: isTwoSided ? -6 : -3)
                }
                if isTwoSided { ends(travel) } else { cap.offset(x: travel * position, y: 2) }
            }
            .modifier(Adjustable(
                position: Binding { position } set: {
                    let new = range.lowerBound + $0 * span
                    set(abs(new - home) < span * 0.02 ? home : new)
                },
                axis: .horizontal, length: travel, isTwoSided: isTwoSided, label: label, valueText: text(value),
                step: { direction, isFine in set(value + direction * (isFine ? 0.01 : 0.05)) },
                reset: { value = home }, editing: editing))
        }
        .frame(height: 17)
    }

    private var cap: some View {
        RoundedRectangle(cornerRadius: 2)
            .fill(LinearGradient(colors: [RGB(0x8d9298).color, RGB(0xc9cdd1).color, RGB(0x858a90).color],
                                 startPoint: .leading, endPoint: .trailing))
            .frame(width: Self.capWidth, height: 15)
            .shadow(color: .black.opacity(0.6), radius: 1, y: 1)
    }

    /// A line as long as the value, with an end to grab on each side.
    private func ends(_ travel: CGFloat) -> some View {
        let reach = travel * position
        return ZStack(alignment: .leading) {
            Rectangle().fill(Palette.lit.color.opacity(0.75)).frame(width: 2 * reach + Self.endWidth, height: 3)
            HStack(spacing: 0) {
                RoundedRectangle(cornerRadius: 1).fill(Palette.lit.color).frame(width: Self.endWidth)
                Spacer(minLength: 0)
                if reach > 0 { RoundedRectangle(cornerRadius: 1).fill(Palette.lit.color).frame(width: Self.endWidth) }
            }
            .frame(width: max(2 * reach + Self.endWidth, Self.endWidth))
        }
        .frame(height: 9)
        .offset(x: travel - reach, y: 5)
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
        SmallSlider(value: width, range: 0...1, home: 1, text: { $0 == 0 ? "Mono" : "\(Int(($0 * 100).rounded())) %" }, label: label,
                    isTwoSided: true, editing: editing)
    }
}
