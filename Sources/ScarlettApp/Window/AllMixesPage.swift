import SwiftUI
import ScarlettCore

/// Every channel's level in every mix.
@MainActor
struct AllMixesPage: View {
    let state: MixerState
    let setup: MixerSetup

    private static let rowHeight: CGFloat = 27
    private static let nameWidth: CGFloat = 170

    var body: some View {
        let strips = setup.usedStrips.filter(state.isShown)
        VStack(spacing: 1) {
            HStack(spacing: 1) {
                Color.clear.frame(width: Self.nameWidth)
                ForEach(setup.mixTabs, id: \.self, content: heading)
            }
            .frame(height: Self.rowHeight)
            ScrollView {
                LazyVStack(spacing: 1) {
                    ForEach(strips, id: \.self) { strip in
                        HStack(spacing: 1) {
                            ChannelNameCell(state: state, setup: setup, channel: strip, visible: strips)
                                .frame(width: Self.nameWidth)
                            ForEach(setup.mixTabs, id: \.self) { SendCell(state: state, setup: setup, channel: strip, mix: $0) }
                        }
                        .frame(height: Self.rowHeight)
                    }
                    if strips.isEmpty {
                        Text("Every channel is hidden. Show some in the channel list of the mixer.")
                            .foregroundStyle(Palette.secondaryText.color).padding(20)
                    }
                }
            }
        }
        .font(.system(size: 11))
        .padding(8)
        .background { Palette.window.color.onTapGesture { state.clearSelection() } }
    }

    private func heading(_ mix: Int) -> some View {
        let name = setup.title(ofMix: mix)
        return Button { AppController.shared.open(mix: mix, of: state) } label: {
            Text(name).fontWeight(.semibold).foregroundStyle(.white).lineLimit(1)
                .padding(.horizontal, 10)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .background(Palette.plate(setup.color(ofMix: mix)).color)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Open \(name) in the mixer")
    }
}

@MainActor
private struct ChannelNameCell: View {
    let state: MixerState
    let setup: MixerSetup
    let channel: Int
    let visible: [Int]
    @State private var isEditing = false

    var body: some View {
        let isSelected = state.selection.contains(channel)
        Button { state.clicked(channel, in: visible) } label: {
            HStack(spacing: 8) {
                (Palette.choice(setup.channels[channel].color) ?? Palette.choices[0]).color.frame(width: 4)
                Text(setup.title(ofChannel: channel)).fontWeight(.semibold).lineLimit(1)
                Spacer(minLength: 0)
                SourceListMeter(state: state, sources: setup.sources(ofStrip: channel).map(\.bus)).frame(width: 30)
            }
            .padding(.trailing, 10)
            .frame(maxHeight: .infinity)
            .background((isSelected ? Palette.selectedRow : Palette.strip).color)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        // Its actions on levels and mutes are in the cells beside it.
        .contextMenu {
            ChannelMenus(state: state, setup: setup, channel: channel, mix: state.selectedMix).name { isEditing = true }
        }
        .popover(isPresented: $isEditing, arrowEdge: .trailing) {
            ChannelEditor(state: state, setup: state.setup ?? setup, channel: channel, mix: nil, wantsName: .constant(true))
        }
    }
}

/// Level and mute of a channel in one mix.
@MainActor
private struct SendCell: View {
    let state: MixerState
    let setup: MixerSetup
    let channel: Int
    let mix: Int
    @State private var isTyping = false

    var body: some View {
        let send = setup[channel, mix]
        let isSilent = !setup.isAudible(channel: channel, bus: mix)
        let label = "\(setup.title(ofChannel: channel)) in \(setup.title(ofMix: mix))"
        let menus = ChannelMenus(state: state, setup: setup, channel: channel, mix: mix)
        HStack(spacing: 1) {
            ZStack {
                if isTyping {
                    LevelField(db: send.level, isTyping: $isTyping, scale: .channel, label: label) {
                        state.resetLevel($0, channel: channel, mix: mix)
                    }
                } else {
                    LevelBar(db: Binding { state.setup?[channel, mix].level ?? 0 } set: {
                        state.setLevel($0, channel: channel, mix: mix)
                    }, scale: .channel, color: setup.color(ofMix: mix), label: label, isSilent: isSilent,
                             reset: { state.resetLevel(channel: channel, mix: mix) }, editing: state.setEditing)
                        .contextMenu { menus.level { isTyping = true } }
                }
            }
            MuteButton(title: "M", label: label, isOn: send.isMuted,
                       impliedBy: isSilent ? "Silenced by another solo" : nil) {
                state.toggleMute(channel: channel, mix: mix)
            }
            .contextMenu { menus.mute }
            .frame(width: 24)
        }
        .padding(3)
        .background(Palette.strip.color)
    }
}
