import SwiftUI
import ScarlettCore

/// The channel list, and one mix with its channels and the outputs.
@MainActor
struct MixerPage: View {
    let state: MixerState
    let setup: MixerSetup
    @AppStorage("scarlett.window.showsChannelList.v1") private var showsList = true
    @State private var channelToRename: Int?
    @FocusState private var isFocused: Bool

    private var mix: Int { setup.mix(of: state.selectedMix) }

    var body: some View {
        HStack(spacing: 0) {
            if showsList {
                ChannelList(state: state, setup: setup, mix: mix, channelToRename: $channelToRename) { isFocused = true }
            }
            VStack(spacing: 0) {
                MixTabs(state: state, setup: setup, mix: mix, showsList: $showsList)
                desk
                    .focusable().focusEffectDisabled().focused($isFocused)
                    .onKeyPress(characters: .init(charactersIn: "mMsS"), action: pressed)
                    .onKeyPress(.escape) {
                        state.clearSelection()
                        return .handled
                    }
            }
        }
        .onChange(of: state.selection) { if !state.selection.isEmpty { isFocused = true } }
    }

    /// M and S, for the selected channels.
    private func pressed(_ press: KeyPress) -> KeyPress.Result {
        guard press.modifiers.isSubset(of: [.shift, .capsLock]), let channel = state.selection.min() else { return .ignored }
        press.characters.lowercased() == "m" ? state.toggleMute(channel: channel, mix: mix)
                                             : state.toggleSolo(channel: channel, mix: mix)
        return .handled
    }

    /// Several have no name to edit, only a colour.
    private func rename(_ channel: Int) {
        if state.selection == [channel] { channelToRename = channel }
    }

    // MARK: - Strips

    private var desk: some View {
        let pinned = state.pinnedStrips, others = state.otherStrips
        return GeometryReader { geometry in
            let widths = DeskWidths(available: geometry.size.width - 16, pinned: pinned.count, channels: others.count,
                                    outputs: state.visibleOutputGroups.count)
            HStack(spacing: DeskWidths.gap) {
                HStack(spacing: DeskWidths.gap) {
                    if !pinned.isEmpty {
                        StripArea(width: widths.pinned) { Text("Pinned") } strips: { channels(pinned, visible: pinned + others) }
                    }
                    if others.isEmpty, pinned.isEmpty {
                        Text(state.noStripsText).padding(20)
                    }
                    if !others.isEmpty {
                        StripArea(width: widths.channels) { Text("Channels") } strips: { channels(others, visible: pinned + others) }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                StripArea(width: widths.outputs) {
                    Text("Outputs")
                    Spacer(minLength: 0)
                    outputsMenu
                } strips: {
                    ForEach(state.visibleOutputGroups, id: \.label) { OutputStripView(state: state, setup: setup, pair: $0) }
                }
            }
            .padding(8)
        }
        .foregroundStyle(Palette.secondaryText.color)
        .background { Palette.window.color.onTapGesture { state.clearSelection() } }
    }

    private func channels(_ strips: [Int], visible: [Int]) -> some View {
        ForEach(strips, id: \.self) {
            ChannelStripView(state: state, setup: setup, channel: $0, mix: mix, visible: visible,
                             editInList: showsList ? { rename($0) } : nil)
        }
    }

    private var outputsMenu: some View {
        Menu {
            ForEach(state.physicalOutputGroups, id: \.label) { group in
                Toggle(group.label, isOn: Binding { state.visiblePairLabels.contains(group.label) } set: { _ in
                    state.userToggleOutputPairVisible(label: group.label)
                })
            }
        } label: {
            Text("Show \(Image(systemName: "chevron.down"))").imageScale(.small)
        }
        .menuIndicator(.hidden)
        .menuStyle(.button).buttonStyle(.plain).fixedSize()
        .help("Choose which outputs to show")
        .accessibilityLabel("Show outputs")
    }
}

/// How the width is shared: outputs are always in view, and the channels
/// scroll in what's left.
struct DeskWidths: Equatable {
    static let gap: CGFloat = 8
    private(set) var pinned: CGFloat = 0
    private(set) var channels: CGFloat = 0
    private(set) var outputs: CGFloat = 0

    /// Of strips with 1 pt between and around them.
    static func width(of count: Int) -> CGFloat {
        count == 0 ? 0 : CGFloat(count) * (StripMetrics.width + 1) + 1
    }

    init(available: CGFloat, pinned: Int, channels: Int, outputs: Int) {
        let gaps = CGFloat((pinned > 0 ? 1 : 0) + (channels > 0 ? 1 : 0)) * Self.gap
        let rest = max(0, available - gaps)
        self.outputs = min(max(Self.width(of: outputs), 90), rest / 2)
        // At least two channels beside the pinned ones, if there are any.
        let left = rest - self.outputs
        self.pinned = min(Self.width(of: pinned), max(0, left - Self.width(of: min(channels, 2))))
        self.channels = min(Self.width(of: channels), left - self.pinned)
    }
}

/// A row of strips under a heading, which scrolls if it doesn't fit.
struct StripArea<Heading: View, Strips: View>: View {
    let width: CGFloat
    @ViewBuilder let heading: Heading
    @ViewBuilder let strips: Strips

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) { heading }.font(.system(size: 11)).lineLimit(1)
                .padding(.horizontal, 6)
                .frame(width: width, height: 18, alignment: .leading)
            ScrollView(.horizontal) {
                HStack(spacing: 1) { strips }.padding(1)
                    .background { Palette.line.color.background(ScrollsWithoutBounce()) }
            }
            .clipShape(RoundedRectangle(cornerRadius: 3))
        }
        .frame(width: width)
    }
}

/// Behind what a horizontal scroll view shows: stops it dead at both ends.
/// SwiftUI can only turn the bounce off for content that fits, and sometimes
/// turns it on again, so this keeps it off.
private struct ScrollsWithoutBounce: NSViewRepresentable {
    final class Finder: NSView {
        private var observation: NSKeyValueObservation?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            observation = enclosingScrollView?.observe(\.horizontalScrollElasticity, options: .initial) { view, _ in
                MainActor.assumeIsolated {
                    if view.horizontalScrollElasticity != .none { view.horizontalScrollElasticity = .none }
                }
            }
        }
    }

    func makeNSView(context: Context) -> Finder { Finder() }
    func updateNSView(_ view: Finder, context: Context) {}
}
