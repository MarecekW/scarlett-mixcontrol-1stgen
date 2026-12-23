import SwiftUI

/// Pan of a channel, or balance of a stereo pair: −1…1.
struct PanSlider: View {
    @Binding var pan: Double
    let label: String
    var editing: (Bool) -> Void = { _ in }

    private static let capWidth: CGFloat = 7

    var body: some View {
        GeometryReader { geometry in
            let travel = geometry.size.width - Self.capWidth
            ZStack(alignment: .topLeading) {
                Capsule().fill(Palette.well.color).frame(height: 3).offset(y: 8)
                if LevelText.pan(pan) != "C" {
                    // On the side the cap isn't.
                    Text(LevelText.pan(pan)).font(.system(size: 9)).foregroundStyle(Palette.text.color)
                        .padding(.horizontal, 2)
                        .frame(maxWidth: .infinity, alignment: pan < 0 ? .trailing : .leading)
                        .offset(y: -3)
                }
                RoundedRectangle(cornerRadius: 2)
                    .fill(LinearGradient(colors: [RGB(0x8d9298).color, RGB(0xc9cdd1).color, RGB(0x858a90).color],
                                         startPoint: .leading, endPoint: .trailing))
                    .frame(width: Self.capWidth, height: 15)
                    .shadow(color: .black.opacity(0.6), radius: 1, y: 1)
                    .offset(x: travel * (pan + 1) / 2, y: 2)
            }
            .modifier(Adjustable(
                position: Binding { (pan + 1) / 2 } set: {
                    let new = (($0 * 2 - 1) * 100).rounded() / 100
                    pan = abs(new) < 0.04 ? 0 : new   // easy to find the centre
                },
                axis: .horizontal, length: travel, label: label, valueText: LevelText.pan(pan),
                step: { direction, isFine in
                    pan = min(max(((pan + direction * (isFine ? 0.01 : 0.05)) * 100).rounded() / 100, -1), 1)
                },
                reset: { pan = 0 }, editing: editing))
        }
        .frame(height: 17)
    }
}
