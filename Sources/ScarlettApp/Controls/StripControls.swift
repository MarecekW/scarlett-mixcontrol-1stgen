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
            .foregroundStyle((isOn ? litText : isImplied ? RGB(0xff9c96) : RGB(0xd0d4d8)).color)
            .background(isOn ? lit.color : .white.opacity(configuration.isPressed ? 0.16 : 0.09))
            .overlay { if isImplied, !isOn { Rectangle().strokeBorder(lit.color) } }
            .contentShape(Rectangle())
    }
}

struct MuteButton: View {
    let title: String
    let label: String
    let isOn: Bool
    var isImplied = false
    let action: () -> Void

    var body: some View {
        Button(title, action: action)
            .buttonStyle(StripButtonStyle(isOn: isOn, lit: Palette.mute, litText: RGB(0xffffff), isImplied: isImplied))
            .help(isImplied && !isOn ? "Silenced by another solo" : "Mute")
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

    var body: some View {
        Button(action: action) {
            HStack(spacing: -2.5) {
                Circle().stroke(lineWidth: 1.3).frame(width: 7, height: 7)
                Circle().stroke(lineWidth: 1.3).frame(width: 7, height: 7)
            }
        }
        .buttonStyle(StripButtonStyle(isOn: isOn))
        .help(isOn ? "Unlink stereo pair" : "Link \(pair) as stereo")
        .accessibilityLabel(isOn ? "Unlink \(pair)" : "Link \(pair)")
    }
}

/// Small switches above a strip: INST, PAD, HI, MONO, DIM.
struct TagButton: View {
    let title: String
    let help: String
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        Button(title, action: action)
            .buttonStyle(StripButtonStyle(isOn: isOn, lit: Palette.tag, fontSize: 9))
            .tracking(-0.2)
            .clipShape(RoundedRectangle(cornerRadius: 2))
            .help(help)
            .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// The menu at the top of a strip that says what feeds it.
struct SourceMenu<Items: View>: View {
    let title: String
    let label: String
    var tint: RGB?
    @ViewBuilder let items: Items

    var body: some View {
        Menu { items } label: {
            Text(title).font(.system(size: 10.5)).tracking(-0.15).foregroundStyle(Palette.text.color)
                .lineLimit(1).minimumScaleFactor(0.85)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .padding(.horizontal, 3)
                .background(tint?.color ?? .black.opacity(0.38))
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
    @Binding var db: Double
    /// Also set from outside, by "Set Level…".
    @Binding var isTyping: Bool
    let scale: LevelScale
    let label: String
    var editing: (Bool) -> Void = { _ in }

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
            } else {
                Button(LevelText.fader(db)) { isTyping = true }
                    .buttonStyle(ReadoutStyle())
                    .help("Click to type a level")
            }
        }
        .modifier(ReadoutFace())
        .accessibilityLabel("\(label) level in dB")
    }

    private func commit() {
        guard isTyping else { return }   // Enter, and then the lost focus
        isTyping = false
        guard let typed = LevelText.parse(text) else { return }
        editing(true)
        db = scale.clamped(typed)
        editing(false)
    }
}

/// The highest peak since it was last cleared.
struct PeakField: View {
    let peak: Double
    let clear: () -> Void

    var body: some View {
        let isClipped = peak >= LevelText.clip
        Button(LevelText.peak(peak), action: clear)
            .buttonStyle(ReadoutStyle())
            .modifier(ReadoutFace(text: isClipped ? RGB(0xffffff) : RGB(0xa9aeb4), fill: isClipped ? Palette.mute.color : nil))
            .help("Highest peak. Click to clear.")
            .accessibilityLabel("Highest peak")
            .accessibilityValue(LevelText.peak(peak))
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
            .background(fill ?? .black.opacity(0.38))
    }
}
