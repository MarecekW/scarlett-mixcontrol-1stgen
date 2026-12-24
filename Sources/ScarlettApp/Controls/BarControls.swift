import SwiftUI

/// Buttons in the window's bars and popovers.
struct BarButtonStyle: ButtonStyle {
    enum Kind { case normal, lit, accent, danger, dangerOn }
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
        case .accent:   return Palette.logo
        case .danger:   return Palette.dangerButton
        case .dangerOn: return Palette.mute
        }
    }

    private var text: RGB {
        switch kind {
        case .normal:   return Palette.text
        case .lit:      return Palette.onLight
        case .danger:   return Palette.dangerText
        case .accent, .dangerOn: return Palette.white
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

/// The app's logo with its glow.
struct AppLogo: View {
    let size: CGFloat

    var body: some View {
        if let logo = AppInfo.logo {
            Image(nsImage: logo).resizable().interpolation(.high)
                .frame(width: size, height: size)
                .clipShape(RoundedRectangle(cornerRadius: size * 0.225, style: .continuous))
                .shadow(color: Palette.logo.color.opacity(0.45), radius: size * 0.3)
                .accessibilityHidden(true)
        }
    }
}

/// A red dot while a newer version is available; Settings has the details.
@MainActor
struct UpdateDot: View {
    var updates = UpdateChecker.shared

    var body: some View {
        if updates.availableUpdate != nil {
            Circle().fill(Palette.meterHigh.color).frame(width: 7, height: 7)
                .allowsHitTesting(false)
                .accessibilityLabel("Update available")
        }
    }
}

extension View {
    func updateDot() -> some View { overlay(alignment: .topTrailing) { UpdateDot().offset(x: 1, y: -1) } }
}
