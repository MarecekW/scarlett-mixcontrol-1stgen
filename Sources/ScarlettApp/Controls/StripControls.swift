import SwiftUI
import ScarlettCore

/// Buttons on strips: flat, lit in a colour while on.
struct StripButtonStyle: ButtonStyle {
    var isOn = false
    var lit = Palette.lit
    var litText = Palette.onLight
    /// Off, but with the same effect: a channel another solo silences.
    var isImplied = false
    var fontSize: CGFloat = 10.5

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: fontSize, weight: .semibold))
            .lineLimit(1)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .foregroundStyle((isOn ? litText : isImplied ? Palette.impliedMute : Palette.buttonText).color)
            .background(isOn ? lit.color : .white.opacity(configuration.isPressed ? 0.16 : 0.09))
            .overlay { if isImplied, !isOn { Rectangle().strokeBorder(lit.color) } }
            .contentShape(Rectangle())
    }
}

struct MuteButton: View {
    let title: String
    let label: String
    let isOn: Bool
    /// Silent anyway, and why.
    var impliedBy: String?
    let action: () -> Void

    private var isImplied: Bool { impliedBy != nil }

    var body: some View {
        Button(title, action: action)
            .buttonStyle(StripButtonStyle(isOn: isOn, lit: Palette.mute, litText: Palette.white, isImplied: isImplied))
            .help(isOn ? "Mute" : impliedBy ?? "Mute")
            .accessibilityLabel("Mute \(label)")
            .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

struct SoloButton: View {
    let label: String
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        Button("S", action: action)
            .buttonStyle(StripButtonStyle(isOn: isOn, lit: Palette.solo))
            .help("Solo in this mix")
            .accessibilityLabel("Solo \(label)")
            .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// Makes two channels one stereo strip, or splits them.
struct PairButton: View {
    /// "1+2"
    let pair: String
    let isOn: Bool
    let action: () -> Void
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            HStack(spacing: -2.5) {
                Circle().stroke(lineWidth: 1.3).frame(width: 7, height: 7)
                Circle().stroke(lineWidth: 1.3).frame(width: 7, height: 7)
            }
        }
        .buttonStyle(StripButtonStyle(isOn: isOn))
        .opacity(isEnabled ? 1 : 0.4)
        .help(isOn ? "Unlink stereo pair" : "Link \(pair) as stereo")
        .accessibilityLabel(isOn ? "Unlink \(pair)" : "Link \(pair)")
    }
}

/// Small switches above a strip: INST, PAD, HI, MONO, DIM.
struct TagButton: View {
    let title: String
    let help: String
    /// What it switches, for VoiceOver.
    let label: String
    let isOn: Bool
    /// Given if it can't be used now, and why.
    var unavailable: String?
    let action: () -> Void

    var body: some View {
        Button(title, action: action)
            .buttonStyle(StripButtonStyle(isOn: isOn, lit: Palette.tag, fontSize: 9))
            .tracking(-0.2)
            .clipShape(RoundedRectangle(cornerRadius: 2))
            .disabled(unavailable != nil)
            .opacity(unavailable != nil && !isOn ? 0.4 : 1)
            .help(unavailable ?? help)
            .accessibilityLabel("\(title) \(label)")
            .accessibilityHint(unavailable ?? help)
            .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// Something that's on, where it can't be switched.
struct TagLabel: View {
    let title: String
    var fill = Palette.tag
    var text = Palette.onLight
    /// What it means.
    let help: String

    var body: some View {
        Text(title).font(.system(size: 9, weight: .semibold)).foregroundStyle(text.color)
            .padding(.horizontal, 3).frame(height: 13)
            .background(fill.color)
            .clipShape(RoundedRectangle(cornerRadius: 2))
            .help(help).accessibilityLabel(help)
    }
}

/// The menu at the top of a strip that says what feeds it.
struct SourceMenu<Items: View>: View {
    let title: String
    let label: String
    var fill = Palette.field
    /// Where there's room for one.
    var showsArrow = false
    @ViewBuilder let items: Items

    var body: some View {
        Menu { items } label: {
            Text(title).font(.system(size: 10.5)).tracking(-0.15).foregroundStyle(Palette.text.color)
                .lineLimit(1).minimumScaleFactor(0.85)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .overlay(alignment: .trailing) {
                    if showsArrow {
                        // VoiceOver would take it for a second menu.
                        Image(systemName: "chevron.up.chevron.down").font(.system(size: 7, weight: .semibold)).accessibilityHidden(true)
                    }
                }
                .padding(.horizontal, showsArrow ? 6 : 3)
                .background(fill)
                .clipShape(RoundedRectangle(cornerRadius: 2))
                .contentShape(Rectangle())
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
        .help(title)
        .accessibilityLabel(label)
        .accessibilityValue(title)
    }
}

/// A level that can be clicked and typed over.
struct LevelField: View {
    let db: Double
    /// Also set from outside, by "Set Level…".
    @Binding var isTyping: Bool
    let scale: LevelScale
    let label: String
    let set: (Double) -> Void

    @State private var text = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        Group {
            if isTyping {
                TextField("", text: $text)
                    .textFieldStyle(.plain).multilineTextAlignment(.center)
                    .focused($isFocused)
                    .onSubmit(commit)
                    .onExitCommand { isTyping = false }
                    .onChange(of: isFocused) { if !isFocused { commit() } }
                    .onAppear {
                        text = db > MixGain.floorDb ? String(format: "%.1f", db) : ""
                        isFocused = true
                    }
                    .onDisappear { commit() }
            } else {
                Button(LevelText.fader(db)) { isTyping = true }
                    .accessibilityValue(LevelText.fader(db) + " dB")
                    .buttonStyle(ReadoutStyle())
                    .help("Click to type a level")
            }
        }
        .modifier(ReadoutFace())
        .accessibilityLabel("\(label) level")
    }

    private func commit() {
        guard isTyping else { return }   // Enter or Esc, and then the lost focus
        isTyping = false
        if let typed = LevelText.parse(text) { set(scale.clamped(typed)) }
    }
}

/// The highest peak since it was last cleared.
struct PeakField: View {
    let peak: Double
    let isClipped: Bool
    let clear: () -> Void

    var body: some View {
        let text = isClipped ? "CLIP" : LevelText.fader(peak)
        Button(text, action: clear)
            .buttonStyle(ReadoutStyle())
            .modifier(ReadoutFace(text: isClipped ? Palette.white : Palette.scaleText, fill: isClipped ? Palette.mute.color : nil))
            .help("Highest peak. Click to clear.")
            .accessibilityLabel("Highest peak")
            .accessibilityValue(text)
    }
}

private struct ReadoutStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(Rectangle())
    }
}

struct ReadoutFace: ViewModifier {
    var text = Palette.text
    var fill: Color?

    func body(content: Content) -> some View {
        content.font(.system(size: 10).monospacedDigit()).lineLimit(1)
            .foregroundStyle(text.color)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(fill ?? Palette.field)
    }
}
