import SwiftUI

/// Buttons in the window's bars and popovers.
struct BarButtonStyle: ButtonStyle {
    enum Kind { case normal, lit, danger, dangerOn }
    var kind = Kind.normal
    var fillsWidth = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 11)).lineLimit(1)
            .foregroundStyle(text.color)
            .padding(.horizontal, 9)
            .frame(maxWidth: fillsWidth ? .infinity : nil)
            .frame(height: 23)
            .background(fill.color)
            .overlay { if kind == .danger { RoundedRectangle(cornerRadius: 5).strokeBorder(Palette.mute.color) } }
            .clipShape(RoundedRectangle(cornerRadius: 5))
            .brightness(configuration.isPressed ? 0.08 : 0)
            .opacity(isEnabled ? 1 : 0.5)
            .contentShape(Rectangle())
    }

    private var fill: RGB {
        switch kind {
        case .normal:   return Palette.button
        case .lit:      return Palette.lit
        case .danger:   return Palette.dangerButton
        case .dangerOn: return Palette.mute
        }
    }

    private var text: RGB {
        switch kind {
        case .normal:   return Palette.text
        case .lit:      return Palette.onLight
        case .danger:   return Palette.dangerText
        case .dangerOn: return Palette.white
        }
    }
}

/// A symbol to click, in bars and lists.
struct IconButton: View {
    let symbol: String
    let label: String
    var color = Palette.secondaryText
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 11))
                .foregroundStyle((isHovered ? Palette.white : color).color)
                .frame(width: 22, height: 21)
                .background { if isHovered { RoundedRectangle(cornerRadius: 3).fill(Palette.button.color) } }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help(label)
        .accessibilityLabel(label)
    }
}

/// Mutes every output, and shows that it's on.
@MainActor
struct MuteAllButton: View {
    let state: MixerState
    var title = "Mute all"

    var body: some View {
        Button(title) { state.userSetMasterMute(!state.masterMuted) }
            .buttonStyle(BarButtonStyle(kind: state.masterMuted ? .dangerOn : .danger))
            .help(state.masterMuted ? "Every output is muted. Click to unmute." : "Mute every output")
            .accessibilityAddTraits(state.masterMuted ? .isSelected : [])
    }
}
