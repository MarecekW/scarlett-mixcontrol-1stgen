import SwiftUI
import ScarlettCore

/// A small mixer under the menu bar icon: the pinned channels in one mix, and
/// the outputs chosen in Settings.
@MainActor
struct MenuBarPanel: View {
    let state: MixerState
    @AppStorage(Self.showsPinnedKey) private var showsPinned = true
    @AppStorage("scarlett.panel.mix.v1") private var chosenMix = 0
    @FocusState private var isFocused: Bool
    @Environment(\.openSettings) private var openSettings

    static let showsPinnedKey = "scarlett.panel.showsPinned.v1"
    /// More than this scroll.
    private static let maxStrips = 6

    var body: some View {
        VStack(spacing: 0) {
            header
            Palette.line.color.frame(height: 1)
            if state.isConnected, let setup = state.setup {
                strips(setup)
            } else {
                Text(message).foregroundStyle(Palette.secondaryText.color)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(width: 250, alignment: .leading).padding(14)
            }
        }
        .font(.system(size: 11))
        .foregroundStyle(Palette.text.color)
        .frame(minWidth: 278)
        .fixedSize()
        .background(Palette.window.color)
        // Takes the focus when it opens, or the first fader would.
        .focusable().focusEffectDisabled().focused($isFocused).defaultFocus($isFocused, true)
        .preferredColorScheme(.dark)
        // The window is kept while it's closed, so there's no `onAppear`.
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) {
            // Channels selected in the mixer would change along, out of sight.
            if AppController.shared.isPanel($0.object) { state.clearSelection() }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) {
            // Take a level that's still being typed.
            if AppController.shared.isPanel($0.object) { ($0.object as? NSWindow)?.makeFirstResponder(nil) }
        }
        .background(WindowAccessor { AppController.shared.attachPanelWindow($0) })
    }

    private var header: some View {
        HStack(spacing: 7) {
            Circle().fill((state.isConnected ? Palette.connected : Palette.inactive).color).frame(width: 6, height: 6)
            Text(state.modelTitle).fontWeight(.semibold)
            Spacer(minLength: 12)
            if state.isConnected, state.setup != nil || state.masterMuted { MuteAllButton(state: state) }
            IconButton(symbol: "macwindow", label: "Open the mixer") { AppController.shared.showMainWindow() }
            // The only way to quit without a Dock icon.
            Menu {
                if let update = UpdateChecker.shared.availableUpdate {
                    Button("\(update.tag) is available…") {
                        AppController.shared.closePanel()
                        NSWorkspace.shared.open(update.page)
                    }
                }
                Button("Settings…") { AppController.shared.showSettings(openSettings) }
                Divider()
                Button("Quit Scarlett MixControl") { AppController.shared.quit() }
            } label: {
                Image(systemName: "gearshape").foregroundStyle(Palette.secondaryText.color)
                    .frame(width: 22, height: 21).contentShape(Rectangle())
            }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
            .updateDot()   // on the menu: a button clips its label
            .help("Settings and Quit")
            .accessibilityLabel("Settings and Quit")
        }
        .lineLimit(1)
        .padding(.leading, 12).padding(.trailing, 8).frame(height: 36)
        .background(Palette.bar.color)
    }

    @ViewBuilder
    private func strips(_ setup: MixerSetup) -> some View {
        let outputs = state.menuBarOutputGroups
        if showsPinned || !outputs.isEmpty {
            HStack(alignment: .top, spacing: 10) {
                if showsPinned { pinned(setup) }
                if !outputs.isEmpty {
                    StripArea(width: width(of: outputs.count)) { Text("Outputs") } strips: {
                        ForEach(outputs, id: \.label) { OutputStripView(state: state, setup: setup, pair: $0) }
                    }
                }
            }
            .foregroundStyle(Palette.secondaryText.color)
            .frame(height: 292)
            .padding(8)
            .environment(\.hasCompactStrips, true)
        } else {
            Text("Nothing to show. Choose what's here in Settings, Menu Bar.")
                .foregroundStyle(Palette.secondaryText.color).padding(14)
        }
    }

    private func pinned(_ setup: MixerSetup) -> some View {
        let strips = state.pinnedStrips
        let mix = setup.mix(of: min(max(chosenMix, 0), setup.mixes.count - 1))
        return StripArea(width: width(of: max(strips.count, 2))) { mixMenu(setup, mix) } strips: {
            ForEach(strips, id: \.self) {
                ChannelStripView(state: state, setup: setup, channel: $0, mix: mix, visible: strips)
            }
            if strips.isEmpty {
                Text("Channels pinned in the mixer show up here").multilineTextAlignment(.center)
                    .padding(9).frame(width: width(of: 2) - 2).frame(maxHeight: .infinity)
                    .background(Palette.list.color)
            }
        }
    }

    private func mixMenu(_ setup: MixerSetup, _ mix: Int) -> some View {
        Menu {
            Picker("Mix", selection: Binding(get: { mix }, set: { chosenMix = $0 })) {
                ForEach(setup.mixTabs, id: \.self) { Text(setup.title(ofMix: $0)).tag($0) }
            }
            .pickerStyle(.inline).labelsHidden()
        } label: {
            HStack(spacing: 6) {
                Circle().fill(setup.color(ofMix: mix).color).frame(width: 7, height: 7)
                Text(setup.title(ofMix: mix)).fontWeight(.semibold).foregroundStyle(Palette.text.color)
                Image(systemName: "chevron.down").font(.system(size: 7, weight: .semibold)).accessibilityHidden(true)
            }
            .contentShape(Rectangle())
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
        .help("The mix these levels belong to")
        .accessibilityLabel("Mix of the pinned channels")
        .accessibilityValue(setup.title(ofMix: mix))
    }

    private func width(of strips: Int) -> CGFloat { DeskWidths.width(of: min(strips, Self.maxStrips)) }

    private var message: String {
        switch state.connection {
        case .connected:                 return "Nothing is set up yet. Open the mixer to start."
        case .unsupported(let profile):  return "\(profile.displayName) isn't supported."
        case .noSoftwareMixer(let name): return "The \(name) has no software mixer. Use its front-panel controls."
        case .waiting, .disconnected:    return "Waiting for a Scarlett to be connected."
        }
    }
}
