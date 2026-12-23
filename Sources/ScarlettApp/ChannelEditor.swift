import SwiftUI
import ScarlettCore

/// Name, colour, width and linking of a channel, or the colour of several.
/// In the sidebar, or in a popover while that's closed.
@MainActor
struct ChannelEditor: View {
    let state: MixerState
    let setup: MixerSetup
    let channel: Int
    let mix: Int
    @FocusState private var isNaming: Bool

    var body: some View {
        let targets = state.targets(of: channel)
        VStack(alignment: .leading, spacing: 7) {
            if targets.count > 1 {
                Text("\(targets.count) channels, moving together").fontWeight(.semibold)
            } else {
                TextField(setup.title(ofChannel: channel), text: Binding {
                    state.setup?.channels[channel].name ?? ""
                } set: { new in
                    state.edit { $0.channels[channel].name = String(new.prefix(24)) }
                })
                .textFieldStyle(.roundedBorder)
                .focused($isNaming)
                .onChange(of: isNaming) { state.setEditing(isNaming) }
                .onDisappear { if isNaming { state.setEditing(false) } }
                .accessibilityLabel("Channel name")
            }
            ColorChoice(selected: targets.count > 1 ? nil : setup.channels[channel].color ?? 0) {
                state.setColor($0 == 0 ? nil : $0, channel: channel)
            }
            if targets.count == 1 {
                if setup.isLinked(channel) {
                    HStack {
                        Text("Width")
                        Slider(value: Binding { state.setup?[channel, mix].width ?? 1 } set: { setWidth(($0 * 100).rounded() / 100) }, in: 0...1, onEditingChanged: state.setEditing)
                        .controlSize(.small)
                        .simultaneousGesture(TapGesture(count: 2).onEnded { setWidth(1) })
                        .simultaneousGesture(TapGesture().modifiers(.option).onEnded { setWidth(1) })
                    }
                    .contextMenu {
                        Button("Full Stereo") { setWidth(1) }
                        Button("Mono") { setWidth(0) }
                    }
                }
                Button(setup.isLinked(channel) ? "Unlink Stereo Pair" : "Link as Stereo Pair") {
                    state.toggleLink(channel: channel)
                }
            }
        }
        .font(.system(size: 12))
        .foregroundStyle(Palette.text.color)
        .padding(9)
        .frame(width: 208)
    }

    private func setWidth(_ width: Double) {
        state.edit { $0[channel, mix].width = width }
    }
}

/// The colours to choose from; index 0 is none.
struct ColorChoice: View {
    let selected: Int?
    let choose: (Int) -> Void

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 3), count: 6), spacing: 3) {
            ForEach(Palette.choices.indices, id: \.self) { index in
                Button { choose(index) } label: {
                    RoundedRectangle(cornerRadius: 2).fill(Palette.choices[index].color).frame(height: 18)
                        .overlay { if index == selected { RoundedRectangle(cornerRadius: 2).strokeBorder(.white, lineWidth: 2) } }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(index == 0 ? "No colour" : "Colour \(index)")
                .accessibilityAddTraits(index == selected ? .isSelected : [])
            }
        }
    }
}
