import SwiftUI
import AppKit

// The activation policy is set after launch from the "Show in Dock" setting
// (see `AppController`): the bundle declares a menu bar app (LSUIElement) so
// no Dock icon flashes up when the setting is off, and a bare Swift Package
// executable has no Info.plist at all.
final class AppDelegate: NSObject, NSApplicationDelegate {
    override init() {
        // Without an .app bundle (we're a Swift Package executable),
        // NSApplication uses the executable filename ("scarlett-app") for
        // the menu-bar title and the Dock label.  Overriding the process
        // name BEFORE NSApp builds the default menu bar gets us the
        // "Scarlett MixControl" title we actually want.
        ProcessInfo.processInfo.processName = "Scarlett MixControl"
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Force AppKit-backed controls (Picker .menu = NSPopUpButton, Menu,
        // context menus, etc.) to use dark appearance regardless of the
        // user's system setting. SwiftUI's .preferredColorScheme only
        // affects SwiftUI views, not the embedded AppKit controls.
        NSApp.appearance = NSAppearance(named: .darkAqua)

        // Activation policy (Dock icon or menu bar only) and whether the
        // mixer window stays open at launch.
        AppController.shared.finishLaunching()
        UpdateChecker.shared.startPeriodicChecks()

        // Runtime icon comes from Contents/Resources/AppIcon.icns (CFBundleIconFile).
        // No NSApp.applicationIconImage override — avoids lockFocus drawing and
        // any Bundle.module access in packaged builds.
    }

    // The app keeps running with the window closed (in the menu bar, or
    // in the Dock with the icon hidden); only Quit ends it.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    // Opening the app again (Finder, Spotlight, Dock click) while it runs
    // brings the mixer back — with no Dock icon there's no other cue.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        AppController.shared.showMainWindow()
        return false
    }
}

@main
struct ScarlettApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @State private var state = MixerState()

    var body: some Scene {
        Window("Scarlett MixControl", id: AppController.mainWindowID) {
            MainWindow(state: state)
                .background(WindowAccessor { AppController.shared.attachMainWindow($0) })
                .frame(minWidth: 900, minHeight: 420)
        }
        // Without this SwiftUI draws a title bar over the page's own.
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1180, height: 540)
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(replacing: .undoRedo) {
                Button("Undo") { undo(Selector(("undo:")), state.undo) }.keyboardShortcut("z")
                Button("Redo") { undo(Selector(("redo:")), state.redo) }.keyboardShortcut("z", modifiers: [.command, .shift])
            }
            CommandGroup(before: .windowSize) {
                ForEach(Array(Page.allCases.enumerated()), id: \.element) { index, page in
                    Button(page.rawValue) {
                        AppController.shared.page = page
                        AppController.shared.showMainWindow()
                    }
                    .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")))
                }
                Divider()
            }
            // Replace the default File-menu commands so we can plug in
            // snapshot Save/Open.  Removed-by-default items (New Window,
            // Print, etc.) stay removed; we just add ours.
            CommandGroup(replacing: .saveItem) {
                Button("Save snapshot…") {
                    exportSnapshot(state: state)
                }
                .keyboardShortcut("s", modifiers: [.command])

                Button("Open snapshot…") {
                    importSnapshot(state: state)
                }
                .keyboardShortcut("o", modifiers: [.command])
            }
        }

        // Cmd+, — also opened from the menu bar panel's gear menu.
        Settings {
            SettingsView(state: state)
        }

        // Can be hidden in Settings, but never together with the Dock
        // icon: one of them is the way back to the app.
        // Read here, not just through a binding, so `body` observes it and
        // a change in Settings takes effect at once.  Only an actual change
        // is written back: SwiftUI pushes the value through the binding on
        // scene updates, and @Observable notifies on every write, so an
        // unconditional write re-runs `body` in an endless loop.
        let showInMenuBar = AppController.shared.showInMenuBar
        MenuBarExtra(isInserted: Binding(
            get: { showInMenuBar },
            set: { if $0 != showInMenuBar { AppController.shared.showInMenuBar = $0 } }
        )) {
            MenuBarPanel(state: state)
        } label: {
            MenuBarIcon(state: state)
        }
        .menuBarExtraStyle(.window)
    }
}

/// The mixer's undo, unless text is being typed: then it's the text's.
@MainActor
private func undo(_ textAction: Selector, _ mixerAction: () -> Void) {
    if NSApp.keyWindow?.firstResponder is NSText {
        NSApp.sendAction(textAction, to: nil, from: nil)
    } else {
        mixerAction()
    }
}

// Also in the presets menu: with the Dock icon hidden there's no File menu.
@MainActor
func exportSnapshot(state: MixerState) {
    NSApp.keyWindow?.makeFirstResponder(nil)   // a name still being typed belongs to this setup
    let panel = NSSavePanel()
    // No `allowedContentTypes`: NSSavePanel would otherwise auto-append
    // the canonical extension of the chosen UTType (e.g. ".json"), which
    // mangles our `.scmx` extension into "…​.scmx.json".
    // The extension is device-agnostic, while the snapshot contents record the
    // originating product ID so routes cannot be applied to the wrong model.
    // Older `.8i6` files still open through the legacy compatibility checks.
    panel.allowsOtherFileTypes = true
    panel.nameFieldStringValue = "ScarlettSnapshot.scmx"
    panel.title = "Save Scarlett snapshot"
    if panel.runModal() == .OK, let url = panel.url {
        do { try state.userExportSnapshot(to: url) }
        catch {
            NSAlert(error: error).runModal()
        }
    }
}

@MainActor
func importSnapshot(state: MixerState) {
    NSApp.keyWindow?.makeFirstResponder(nil)   // a name still being typed belongs to this setup
    let panel = NSOpenPanel()
    // No content-type filter — the user might have a `.scmx`, an older
    // `.8i6`, or a `.json` file (all valid; contents are checked at decode time).
    panel.allowsMultipleSelection = false
    panel.title = "Open Scarlett snapshot"
    if panel.runModal() == .OK, let url = panel.url {
        do { try state.userImportSnapshot(from: url) }
        catch {
            NSAlert(error: error).runModal()
        }
    }
}
