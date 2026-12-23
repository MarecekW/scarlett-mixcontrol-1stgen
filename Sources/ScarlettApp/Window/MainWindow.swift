import SwiftUI
import ScarlettCore

enum Page: String, CaseIterable, Identifiable {
    case mixer = "Mixer", routing = "Routing", device = "Device"
    var id: Self { self }
}

@MainActor
struct MainWindow: View {
    let state: MixerState
    @Bindable private var app = AppController.shared
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(spacing: 0) {
            TitleBar(state: state, page: $app.page)
            // Also keeps the pages off the title bar: a scroll view that
            // touches it reaches under it, and takes the clicks there.
            Rectangle().fill(Palette.line.color).frame(height: 1)
            Group {
                switch app.page {
                case .device: DeviceView(state: state)   // its log is there to find out why nothing connects
                case .mixer:
                    if state.isConnected, state.setup == nil {
                        PageWithoutSetup(state: state)
                    } else {
                        whenReady { MixerPage(state: state, setup: $0) }
                    }
                case .routing: whenReady { _ in RoutingView(state: state) }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Palette.window.color)
        .ignoresSafeArea(edges: .top)
        .foregroundStyle(Palette.text.color)
        .preferredColorScheme(.dark)
        .onAppear { app.openWindowAction = openWindow }
    }

    @ViewBuilder
    private func whenReady(@ViewBuilder _ page: (MixerSetup) -> some View) -> some View {
        if state.isConnected, let setup = state.setup {
            page(setup)
        } else {
            StatusMessage(state: state)
        }
    }
}

/// Behind the window's own buttons: status, pages, presets and settings.
@MainActor
private struct TitleBar: View {
    let state: MixerState
    @Binding var page: Page
    @State private var showsPresets = false
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        HStack(spacing: 0) {
            Color.clear.frame(width: 78)   // close, minimise, zoom
            status
            pages
            Spacer(minLength: 10)
            HStack(spacing: 10) {
                if state.isConnected {
                    // The mixer has its own, once there is one.
                    if page == .mixer ? state.setup == nil : state.masterMuted {
                        MuteAllButton(state: state, title: state.masterMuted ? "Outputs muted, click to unmute" : "Mute all")
                    }
                    presets
                }
                IconButton(symbol: "gearshape", label: "Settings") { AppController.shared.showSettings(openSettings) }
                    .updateDot()
            }
            .padding(.trailing, 12)
        }
        .frame(height: 40)
        .background(Palette.bar.color)
    }

    private var status: some View {
        let (color, detail) = statusText
        return Button { page = .device } label: {
            HStack(spacing: 6) {
                Circle().fill(color.color).frame(width: 6, height: 6)
                VStack(alignment: .leading, spacing: 0) {
                    Text(state.profile.modelName).font(.system(size: 12.5, weight: .semibold))
                    Text(detail).font(.system(size: 10))
                        .foregroundStyle((state.isConnected && !state.syncLocked ? color : Palette.secondaryText).color)
                }
                .lineLimit(1)
            }
            .frame(width: 136, height: 40, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Open Device")
    }

    private var statusText: (RGB, String) {
        guard state.isConnected else { return (Palette.inactive, "Not connected") }
        guard state.syncLocked else { return (Palette.meterMid, "No clock lock") }
        let rate = (Double(state.sampleRate) / 1000).formatted(.number.precision(.fractionLength(0...1)))
        let clock = state.clock == .internalClock ? "internal" : state.clock.displayName
        return (Palette.connected, "\(rate) kHz, \(clock) clock")
    }

    private var pages: some View {
        HStack(spacing: 0) {
            Rectangle().fill(Palette.line.color).frame(width: 1)
            ForEach(Page.allCases) { item in
                Button { page = item } label: {
                    Text(item.rawValue)
                        .font(.system(size: 11, weight: item == page ? .semibold : .regular))
                        .foregroundStyle((item == page ? Palette.white : Palette.secondaryText).color)
                        .padding(.horizontal, 13).frame(height: 40)
                        .background { if item == page { Palette.window.color } }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(item == page ? .isSelected : [])
                Rectangle().fill(Palette.line.color).frame(width: 1)
            }
        }
        .frame(height: 40)
    }

    private var presets: some View {
        Button { showsPresets = true } label: {
            HStack(spacing: 6) {
                Text((state.loadedPresetName ?? "No preset") + (state.loadedPresetModified ? " *" : ""))
                    .fontWeight(.semibold).truncationMode(.middle)
                Image(systemName: "chevron.down").font(.system(size: 8, weight: .semibold))
            }
            .frame(maxWidth: 190)
            .fixedSize()
        }
        .buttonStyle(BarButtonStyle())
        .help(state.loadedPresetModified ? "Presets. Changed since it was loaded." : "Presets")
        .popover(isPresented: $showsPresets, arrowEdge: .bottom) {
            PresetsMenu(state: state) { showsPresets = false }
        }
    }
}

/// What can be controlled while the mixer's settings aren't known: outputs
/// and input switches.
@MainActor
private struct PageWithoutSetup: View {
    let state: MixerState

    var body: some View {
        GeometryReader { geometry in
            HStack(spacing: DeskWidths.gap) {
                VStack(spacing: 10) {
                    StatusMessage(state: state)
                    inputs
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                OutputArea(state: state, setup: MixerSetup(profile: state.profile),
                           width: DeskWidths(available: geometry.size.width - 16, pinned: 0, channels: 0,
                                             outputs: state.visibleOutputGroups.count).outputs)
            }
            .padding(8)
        }
    }

    private var inputs: some View {
        let profile = state.profile
        let inputs = Set(profile.impedanceChannels + profile.padChannels + profile.hiLoChannels).sorted()
        return HStack(alignment: .top, spacing: 10) {
            ForEach(inputs, id: \.self) { input in
                VStack(alignment: .leading, spacing: 4) {
                    Text("Analog \(input)").font(.system(size: 11)).foregroundStyle(Palette.secondaryText.color)
                    HStack(spacing: 2) { InputSwitches(state: state, label: "Analog \(input)", inputs: [input]) }
                        .frame(height: 16)
                }
                .frame(width: StripMetrics.width - 10)
            }
        }
    }
}

/// In place of a page that has nothing to show.
@MainActor
private struct StatusMessage: View {
    let state: MixerState

    var body: some View {
        let (title, text) = message
        VStack(spacing: 12) {
            Text(title).font(.system(size: 17, weight: .semibold))
            Text(text).font(.system(size: 13)).foregroundStyle(Palette.secondaryText.color)
                .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                if state.isConnected {
                    Button("Set up now") { state.userCompleteFirstLaunch(applyDefaults: true) }
                        .buttonStyle(BarButtonStyle(kind: .lit))
                    if state.showFirstLaunchPrompt {
                        Button("Leave as it is") { state.userCompleteFirstLaunch(applyDefaults: false) }
                            .buttonStyle(BarButtonStyle())
                    }
                } else if !state.connection.isTerminalForThisDevice {
                    Button("Retry") { state.attemptConnect() }.buttonStyle(BarButtonStyle())
                }
            }
        }
        .frame(maxWidth: 430)
        .padding(20)
    }

    private var message: (String, String) {
        let models = "8i6, 6i6, 18i6, 18i8 or 18i20"
        switch state.connection {
        case .connected where state.showFirstLaunchPrompt:
            return ("Set up your \(state.profile.modelName)?",
                    "This Scarlett can't tell the app how its mixer is set. Start from the standard setup, or leave the "
                    + "interface as it is. It keeps sounding the same until you set it up.")
        case .connected:
            return ("Nothing is set up yet",
                    "The interface still sounds as it did. To use the mixer, start from the standard setup.")
        case .waiting:
            return ("Waiting for a Scarlett", "Connect a 1st-generation Scarlett \(models). It's found by itself.")
        case .disconnected(let reason):
            return ("The Scarlett isn't connected", "\(reason). The app keeps trying to connect.")
        case .unsupported(let profile):
            return ("\(profile.displayName) isn't supported yet",
                    "This version controls the 1st-generation \(models).")
        case .noSoftwareMixer(let name):
            return ("The \(name) has no software mixer",
                    "There's nothing to control over USB. Use its Direct Monitor switch and knobs. "
                    + "macOS plays and records through it as usual.")
        }
    }
}
