import SwiftUI
import ScarlettCore

/// All channels, to show, hide, pin and select, with an editor for the
/// selected ones.
@MainActor
struct ChannelList: View {
    let state: MixerState
    let setup: MixerSetup
    let mix: Int
    /// The channel to put the cursor in the name of.
    @Binding var channelToRename: Int?
    let releasedKeyboard: () -> Void

    static let width: CGFloat = 208

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(state.stripGroups) { group in
                        heading(group)
                        ForEach(group.strips, id: \.self) { row($0) }
                    }
                    AddChannelMenu(setup: setup, profile: state.profile) { source, isStereo in
                        channelToRename = state.addChannel(source, isStereo: isStereo)
                    }
                }
            }
            if let channel = state.selection.min() {
                ChannelEditor(state: state, setup: setup, channel: channel, mix: mix, wantsName: Binding {
                    channelToRename == channel
                } set: { _ in
                    channelToRename = nil
                }, releasedKeyboard: releasedKeyboard)
                    .background(Palette.groupHeading.color)
                    .overlay(alignment: .top) { Rectangle().fill(Palette.line.color).frame(height: 1) }
            }
        }
        .font(.system(size: 11))
        .frame(width: Self.width)
        .background { Palette.list.color.onTapGesture { state.clearSelection() } }
        .overlay(alignment: .trailing) { Rectangle().fill(Palette.line.color).frame(width: 1) }
    }

    private func heading(_ group: MixerState.StripGroup) -> some View {
        let isAnyShown = group.strips.contains(where: state.isShown)
        return HStack(spacing: 0) {
            Text(group.title).foregroundStyle(Palette.secondaryText.color)
            Spacer()
            ShowButton(isShown: isAnyShown, name: "all \(group.title)") {
                state.setShown(!isAnyShown, channels: group.strips)
            }
        }
        .padding(.leading, 8).padding(.trailing, 6).frame(height: 21)
        .background(Palette.groupHeading.color)
        .overlay(alignment: .bottom) { Rectangle().fill(Palette.line.color).frame(height: 1) }
    }

    private func row(_ channel: Int) -> some View {
        let name = setup.title(ofChannel: channel)
        let isShown = state.isShown(channel), isPinned = state.isPinned(channel)
        let isSelected = state.selection.contains(channel)
        return HStack(spacing: 0) {
            Rectangle().fill((Palette.choice(setup.channels[channel].color) ?? Palette.choices[0]).color).frame(width: 4)
            Button { state.clicked(channel, in: state.stripGroups.flatMap(\.strips)) } label: {
                Text(name).lineLimit(1).padding(.leading, 7)
                    .foregroundStyle((isShown ? Palette.text : Palette.inactive).color)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(isSelected ? .isSelected : [])
            SourceListMeter(state: state, sources: setup.sources(ofStrip: channel).map(\.bus)).frame(width: 30).padding(.horizontal, 5)
            IconButton(symbol: isPinned ? "pin.fill" : "pin", label: "\(isPinned ? "Unpin" : "Pin") \(name)",
                       color: isPinned ? Palette.pin : Palette.inactive) { state.togglePin(channel: channel) }
            ShowButton(isShown: isShown, name: name) { state.setShown(!isShown, channels: state.targets(of: channel)) }
        }
        .padding(.trailing, 6).frame(height: 23)
        .background { if isSelected { Palette.selectedRow.color } }
        .overlay(alignment: .bottom) { Rectangle().fill(Palette.window.color).frame(height: 1) }
        .contextMenu {
            ChannelMenus(state: state, setup: setup, channel: channel, mix: mix).name {
                state.select(only: channel)
                channelToRename = channel
            }
        }
    }
}

/// The inputs that aren't in the mixer yet, by kind.
private struct AddChannelMenu: View {
    let setup: MixerSetup
    let profile: DeviceProfile
    let add: (_ source: SignalSource, _ isStereo: Bool) -> Void

    var body: some View {
        let isFull = setup.freeChannel(isStereo: false) == nil
        let available = profile.matrixChannelSources.map { profile.signalSource(fromWireByte: $0.byte) }
        Menu {
            ForEach(SignalSource.kinds, id: \.name) { kind in
                let sources = kind.sources.filter(available.contains)
                if !sources.isEmpty {
                    Menu(kind.name) {
                        // What's usual for the kind first.
                        if kind.name == "Analog" {
                            single(sources)
                            Divider()
                            Menu("Stereo Pair") { pairs(sources) }
                        } else {
                            pairs(sources)
                            Divider()
                            Menu("One Side") { single(sources) }
                        }
                    }
                    .disabled(sources.allSatisfy(setup.isInUse))
                }
            }
        } label: {
            HStack(spacing: 6) {
                if !isFull { Image(systemName: "plus").accessibilityHidden(true) }
                Text(isFull ? "All \(setup.channels.count) mixer channels are in use" : "Add channel")
                Spacer(minLength: 0)
            }
            .foregroundStyle((isFull ? Palette.inactive : Palette.text).color)
            .padding(.leading, 11).frame(height: 27).contentShape(Rectangle())
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
        .disabled(isFull)
    }

    private func single(_ sources: [SignalSource]) -> some View {
        ForEach(sources) { source in
            Button(source.displayName) { add(source, false) }.disabled(setup.isInUse(source))
        }
    }

    private func pairs(_ sources: [SignalSource]) -> some View {
        ForEach(SignalSource.stereoPairs(in: sources)) { pair in
            Button(pair.name) { add(pair.left, true) }
                .disabled(setup.isInUse(pair.left) || setup.isInUse(pair.right) || setup.freeChannel(isStereo: true) == nil)
        }
    }
}

private struct ShowButton: View {
    let isShown: Bool
    let name: String
    let action: () -> Void

    var body: some View {
        IconButton(symbol: isShown ? "eye" : "eye.slash", label: "\(isShown ? "Hide" : "Show") \(name)",
                   color: isShown ? Palette.lit : Palette.inactive, action: action)
    }
}
