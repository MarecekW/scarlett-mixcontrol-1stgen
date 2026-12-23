import AppKit
import ServiceManagement
import SwiftUI
import ScarlettCore

enum SettingsSection: String, CaseIterable, Identifiable {
    case general = "General", menuBar = "Menu Bar", shortcuts = "Shortcuts", updates = "Updates", about = "About"
    var id: Self { self }
}

/// The Settings window (Cmd-, or a gear).
@MainActor
struct SettingsView: View {
    let state: MixerState
    @Bindable private var app = AppController.shared

    init(state: MixerState) { self.state = state }

    var body: some View {
        HStack(spacing: 0) {
            sections
            Palette.line.color.frame(width: 1)
            Group {
                switch app.settingsSection {
                case .general:   GeneralSettings(state: state)
                case .menuBar:   MenuBarSettings(state: state)
                case .shortcuts: ShortcutList()
                case .updates:   UpdateSettings()
                case .about:     AboutView()
                }
            }
            .formStyle(.grouped)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .frame(width: 600, height: 400)
        .background(Palette.window.color)
        .preferredColorScheme(.dark)
        .background(WindowAccessor { AppController.shared.attachSettingsWindow($0) })
        .onAppear { UpdateChecker.shared.checkIfNeeded() }
    }

    private var sections: some View {
        VStack(spacing: 2) {
            ForEach(SettingsSection.allCases) { section in
                let isOpen = section == app.settingsSection
                Button { app.settingsSection = section } label: {
                    HStack {
                        Text(section.rawValue)
                        Spacer()
                        if section == .updates { UpdateDot() }
                    }
                    .foregroundStyle((isOpen ? Palette.white : Palette.text).color)
                    .padding(.horizontal, 10).frame(height: 28)
                    .background { if isOpen { RoundedRectangle(cornerRadius: 5).fill(Color.accentColor) } }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isOpen ? .isSelected : [])
            }
            Spacer()
        }
        .padding(8)
        .frame(width: 168)
        .background(Palette.list.color)
    }
}

/// Small print under settings.
private struct Note: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: - General

@MainActor
private struct GeneralSettings: View {
    @Bindable var state: MixerState
    @Bindable private var app = AppController.shared
    @State private var loginItem = LoginItem()

    init(state: MixerState) { self.state = state }

    var body: some View {
        Form {
            Section {
                Toggle("Launch at login", isOn: Binding { loginItem.isEnabled } set: { loginItem.setEnabled($0) })
                    .disabled(!LoginItem.isAvailable)
                if let note = loginItem.note { Note(note) }
                if loginItem.needsApproval {
                    Button("Open Login Items Settings…") { SMAppService.openSystemSettingsLoginItems() }
                }
            }
            Section {
                Toggle("Show in menu bar", isOn: $app.showInMenuBar).disabled(!app.showInDock)
                Toggle("Show in Dock", isOn: $app.showInDock).disabled(!app.showInMenuBar)
            } footer: {
                Note(whereToFindIt)
            }
            if state.profile.hasHardwareMonitorControls {
                Section {
                    Toggle("Front knob controls Monitor", isOn: $state.frontPanelControlsMonitor)
                } footer: {
                    Note("The volume knob, Dim and Mute on the interface work on the Monitor outputs while this app runs.")
                }
            }
        }
        // It can also be removed in System Settings.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            loginItem.refresh()
        }
        .onAppear { loginItem.refresh() }
    }

    private var whereToFindIt: String {
        switch (app.showInMenuBar, app.showInDock) {
        case (true, true):  return "Closing the mixer window keeps the app running in the menu bar."
        case (true, false): return "The app has no Dock icon and isn't in the app switcher. Open the mixer from the menu bar."
        default:            return "Closing the mixer window keeps the app running. Click its Dock icon to open it again. "
                                 + "One of the two always stays on."
        }
    }
}

// MARK: - Menu bar

@MainActor
private struct MenuBarSettings: View {
    let state: MixerState
    @AppStorage(MenuBarPanel.showsPinnedKey) private var showsPinned = true

    var body: some View {
        Form {
            if !AppController.shared.showInMenuBar {
                Section { Note("The menu bar icon is off. Turn it on in General.") }
            }
            Section {
                Toggle("Pinned channels", isOn: $showsPinned)
                if state.isConnected {
                    ForEach(state.menuBarEligibleGroups, id: \.label) { pair in
                        Toggle(pair.label, isOn: Binding { state.menuBarPairLabels.contains(pair.label) } set: { _ in
                            state.userToggleMenuBarOutput(label: pair.label)
                        })
                    }
                }
            } header: {
                Text("Show in the menu bar panel")
            } footer: {
                if !state.isConnected { Note("Connect the Scarlett to choose its outputs.") }
            }
        }
    }
}

// MARK: - Shortcuts

private struct ShortcutList: View {
    private let groups: [(String, [(String, String)])] = [
        ("Faders and pans", [
            ("Reset", "Double-click or ⌥-click"), ("Fine adjustment", "⇧-drag"), ("Change without grabbing", "⌥-scroll"),
            ("Step", "Arrow keys, ⇧ for finer"), ("More", "Right-click"),
        ]),
        ("Channels", [
            ("Select several", "⌘-click or ⇧-click"), ("Mute or solo the selected", "M, S"),
            ("Solo only one", "⌥-click S"), ("Deselect", "Esc"),
        ]),
        ("Window", [
            ("Undo, redo", "⌘Z, ⇧⌘Z"), ("Mixer, All mixes, Routing, Device", "⌘1 to ⌘4"),
            ("Save or open a snapshot", "⌘S, ⌘O"), ("Settings", "⌘,"),
        ]),
    ]

    var body: some View {
        Form {
            ForEach(groups, id: \.0) { title, shortcuts in
                Section(title) {
                    ForEach(shortcuts, id: \.0) { name, keys in LabeledContent(name, value: keys) }
                }
            }
        }
    }
}

// MARK: - Updates

@MainActor
private struct UpdateSettings: View {
    @Bindable private var updates = UpdateChecker.shared

    init() {}

    var body: some View {
        Form {
            if let update = updates.availableUpdate {
                Section {
                    LabeledContent {
                        Button("Download…") { NSWorkspace.shared.open(update.page) }.buttonStyle(.borderedProminent)
                    } label: {
                        Text("\(update.tag) is available").fontWeight(.semibold)
                        Text("Opens its page on GitHub, with what's new")
                    }
                }
            }
            Section {
                LabeledContent("Installed version", value: AppInfo.displayVersion)
                Toggle("Check for updates automatically", isOn: $updates.checksAutomatically)
                Toggle("Include beta versions", isOn: $updates.includesBetas)
            }
            Section {
                HStack {
                    Button("Check now") { Task { await updates.check() } }.disabled(updates.status == .checking)
                    if let result { Note(result) }
                }
            }
        }
    }

    private var result: String? {
        switch updates.status {
        case .idle:     return nil
        case .checking: return "Checking…"
        case .failed:   return "Couldn't reach GitHub. Try again later."
        case .done:
            if updates.installed == nil { return "This is a development build, so there's nothing to compare." }
            return updates.availableUpdate == nil ? "You have the latest version." : nil
        }
    }
}

// MARK: - About

private struct AboutView: View {
    var body: some View {
        VStack(spacing: 10) {
            AppLogo(size: 84).padding(.bottom, 8)
            Text("Scarlett MixControl").font(.title2.bold())
            Text("Community Edition, \(AppInfo.displayVersion)").foregroundStyle(.secondary)
            Text("A community replacement for Focusrite's discontinued MixControl, which no longer detects the hardware "
                 + "on modern macOS. Not made or supported by Focusrite.")
                .multilineTextAlignment(.center)
            Text("Built by @MarecekW.").foregroundStyle(.secondary)
            Link("View on GitHub", destination: AppInfo.repositoryURL)
        }
        .padding(24)
        .frame(maxHeight: .infinity)
    }
}
