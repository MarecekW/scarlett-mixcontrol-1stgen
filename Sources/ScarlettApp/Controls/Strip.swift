import SwiftUI

private struct CompactStripsKey: EnvironmentKey { static let defaultValue = false }

extension EnvironmentValues {
    /// Strips in the menu bar panel have only what's needed most.
    var hasCompactStrips: Bool {
        get { self[CompactStripsKey.self] }
        set { self[CompactStripsKey.self] = newValue }
    }
}

enum StripMetrics {
    static let width: CGFloat = 72
}

/// The frame every strip is built in, so the parts of all strips line up:
/// channels, outputs and the menu bar panel.
struct Strip<Source: View, Tags: View, Pan: View, Buttons: View, Level: View, Readout: View, Plate: View>: View {
    let name: String
    let background: RGB
    /// "5+6", "Out 1+2"
    let number: String
    var isSelected = false
    /// Click where there's no control.
    var clicked: (() -> Void)?
    @Environment(\.hasCompactStrips) private var isCompact
    @ViewBuilder let source: Source
    @ViewBuilder let tags: Tags
    @ViewBuilder let pan: Pan
    @ViewBuilder let buttons: Buttons
    @ViewBuilder let level: Level
    @ViewBuilder let readout: Readout
    @ViewBuilder let plate: Plate

    var body: some View {
        VStack(spacing: 0) {
            Group {
                source.frame(height: 20).padding(.top, 6)
                if !isCompact {
                    HStack(spacing: 2) { tags }.frame(maxWidth: .infinity).frame(height: 16).padding(.top, 4)
                    VStack(spacing: 6) { pan }.frame(maxWidth: .infinity).frame(height: 40, alignment: .top).padding(.top, 4)
                }
                HStack(spacing: 1) { buttons }.frame(maxWidth: .infinity).frame(height: 20)
                    .clipShape(RoundedRectangle(cornerRadius: 2)).padding(.top, 5)
                HStack(spacing: 0) { level }.frame(minHeight: 110, maxHeight: .infinity).padding(.top, 4)
                HStack(spacing: 1) { readout }.frame(height: 17)
                if !isCompact {
                    Text(number).font(.system(size: 9.5)).foregroundStyle(Palette.scaleText.color)
                        .frame(maxWidth: .infinity, alignment: .leading).frame(height: 16).padding(.top, 3).allowsHitTesting(false)
                }
            }
            .padding(.horizontal, 5)
            .padding(.bottom, isCompact ? 4 : 0)
            plate
        }
        .frame(width: StripMetrics.width)
        .background { background.color.onTapGesture { clicked?() } }
        .overlay(alignment: .leading) { Rectangle().fill(.white.opacity(0.05)).frame(width: 1) }
        .overlay { if isSelected { Rectangle().strokeBorder(Palette.lit.color) } }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(name)
    }
}

/// The name at the bottom of a strip.
struct NamePlate: View {
    let name: String
    let color: RGB
    var isSelected = false
    var isSilent = false

    var body: some View {
        Text(name).font(.system(size: 11, weight: .semibold)).foregroundStyle(.white)
            .opacity(isSilent ? 0.75 : 1).lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 6).frame(height: 26)
            .background(color.color)
            .overlay(alignment: .top) { if isSelected { Rectangle().fill(.white).frame(height: 3) } }
            .contentShape(Rectangle())
            .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
