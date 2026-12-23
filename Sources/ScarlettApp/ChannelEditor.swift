import SwiftUI
import ScarlettCore

/// Name, colour, width and linking of a channel, or the colour of several.
/// In the sidebar, or in a popover while that's closed.
@MainActor
struct ChannelEditor: View {
    let state: MixerState
    let setup: MixerSetup
    let channel: Int
    /// The mix to show the stereo width in, if any.
    let mix: Int?
    /// Set to put the cursor in the name.
    @Binding var wantsName: Bool
    var releasedKeyboard: () -> Void = {}

    var body: some View {
        let targets = state.targets(of: channel)
        VStack(alignment: .leading, spacing: 7) {
            if targets.count > 1 {
                Text("\(targets.count) channels, moving together").fontWeight(.semibold)
            } else {
                NameField(name: setup.channels[channel].name, placeholder: setup.title(ofChannel: channel),
                          label: "Channel name", wantsFocus: $wantsName, rename: { new in
                    // Also called when the field goes away with its channel.
                    guard state.setup?.usedStrips.contains(channel) == true else { return }
                    state.edit { $0.channels[channel].name = new }
                }, releasedKeyboard: releasedKeyboard)
                .id(channel)
            }
            ColorChoice(selected: targets.count > 1 ? nil : setup.channels[channel].color ?? 0) {
                state.setColor($0 == 0 ? nil : $0, channel: channel)
            }
            if targets.count == 1 {
                if let mix, setup.isLinked(channel), setup.isStereoMix(mix) {
                    HStack {
                        Text("Width")
                        SmallSlider.width(Binding(get: { state.setup?[channel, mix].width ?? 1 }, set: { setWidth($0, mix) }),
                                          label: "\(setup.title(ofChannel: channel)) width", editing: state.setEditing)
                    }
                    .contextMenu {
                        Button("Full Stereo") { setWidth(1, mix) }
                        Button("Mono") { setWidth(0, mix) }
                    }
                }
                Button(setup.isLinked(channel) ? "Unlink stereo pair"
                       : "Link \(MixerSetup.pairNumber(of: channel)) as stereo") { state.toggleLink(channel: channel) }
                    .buttonStyle(BarButtonStyle(fillsWidth: true))
                    .disabled(!setup.canLink(channel))
            }
        }
        .font(.system(size: 12))
        .foregroundStyle(Palette.text.color)
        .padding(9)
        .frame(width: ChannelList.width)
    }

    private func setWidth(_ width: Double, _ mix: Int) {
        state.edit { $0[channel, mix].width = width }
    }
}

/// The colours to choose from; index 0 is grey, which channels have at first.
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
                .accessibilityLabel(index == 0 ? "Grey" : "Colour \(index)")
                .accessibilityAddTraits(index == selected ? .isSelected : [])
            }
        }
    }
}
