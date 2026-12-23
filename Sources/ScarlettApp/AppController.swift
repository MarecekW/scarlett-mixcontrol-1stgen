import SwiftUI
import AppKit

/// App-level lifecycle shared by the app delegate, the main window and the
/// menu bar panel: the Dock-icon policy, (re)opening the mixer window, and
/// quitting.  The app keeps running with no window open — the menu bar icon
/// or the Dock icon (at least one is always shown) brings the mixer back.
@MainActor
@Observable
final class AppController {
    static let shared = AppController()

    /// Not "main" as before v0.3.0: macOS keeps a window's size by this, and
    /// the old one was much taller.
    static let mainWindowID = "mixer"

    /// The page in the main window.
    var page = Page.mixer

    func open(mix: Int, of state: MixerState) {
        state.selectedMix = mix
        page = .mixer
    }

    /// The section in the Settings window.
    var settingsSection = SettingsSection.general

    private static let showInDockKey   = "scarlett.app.showInDock.v1"
    private static let showInMenuBarKey = "scarlett.app.showInMenuBar.v1"
    private static let hasLaunchedKey  = "scarlett.app.hasLaunched.v1"

    /// Whether the app has a Dock icon — and with it a Cmd+Tab entry and the
    /// top menu bar.  Off = a menu-bar-only utility (`.accessory` policy).
    var showInDock: Bool {
        didSet {
            guard showInDock != oldValue else { return }
            UserDefaults.standard.set(showInDock, forKey: Self.showInDockKey)
            applyActivationPolicy()
            // One of the two always stays, or there'd be no way back.
            if !showInDock { showInMenuBar = true }
        }
    }

    /// Whether the menu bar icon (and with it the panel) is shown.  Also
    /// turned off by Cmd-dragging the icon out of the menu bar.
    var showInMenuBar: Bool {
        didSet {
            guard showInMenuBar != oldValue else { return }
            UserDefaults.standard.set(showInMenuBar, forKey: Self.showInMenuBarKey)
            if !showInMenuBar { showInDock = true }
        }
    }

    /// SwiftUI's `openWindow`, captured from a view's environment — AppKit
    /// code (the app delegate) has no other way to open a SwiftUI scene once
    /// its window has been closed.  Set by both the menu bar icon and the
    /// mixer view, so it's there even if the status item is hidden.
    @ObservationIgnored var openWindowAction: OpenWindowAction?

    /// The mixer window, recorded by a `WindowAccessor` each time SwiftUI
    /// creates it.  Weak: SwiftUI owns it and may discard it on close.
    @ObservationIgnored private weak var mainWindow: NSWindow?
    /// The Settings window, recorded the same way.
    @ObservationIgnored private weak var settingsWindow: NSWindow?
    /// The menu bar panel's window, which AppKit keeps and orders out
    /// while the panel is closed.
    @ObservationIgnored private weak var panelWindow: NSWindow?

    /// Set at launch when the app should start in the menu bar only; the
    /// window SwiftUI opens at launch is closed as soon as it attaches.
    @ObservationIgnored private var closeWindowOnAttach = false

    private init() {
        let defaults = UserDefaults.standard
        // Defaults: a regular app with a Dock icon, no menu bar icon.  An
        // older setup that already hid the Dock icon predates this setting
        // and relied on the menu bar icon, so it keeps it.
        let storedDock = defaults.object(forKey: Self.showInDockKey) as? Bool
        let dock = storedDock ?? true
        let menuBar = defaults.object(forKey: Self.showInMenuBarKey) as? Bool ?? (storedDock == false)
        showInDock = dock || !menuBar
        showInMenuBar = menuBar
    }

    // MARK: - Launch

    func finishLaunching() {
        NSApp.setActivationPolicy(showInDock ? .regular : .accessory)

        // With the Dock icon hidden the app starts quietly in the menu bar
        // (as at login).  The very first run always shows the window so a
        // new user isn't left wondering where the app went.
        let defaults = UserDefaults.standard
        let firstRun = !defaults.bool(forKey: Self.hasLaunchedKey)
        defaults.set(true, forKey: Self.hasLaunchedKey)

        if showInDock || firstRun {
            NSApp.activate(ignoringOtherApps: true)
        } else if let win = mainWindow {
            win.close()
        } else {
            closeWindowOnAttach = true
        }
    }

    // MARK: - Main window

    /// Called by a `WindowAccessor` once the mixer view is in a window.
    func attachMainWindow(_ win: NSWindow) {
        mainWindow = win

        win.styleAsMainWindow()
        win.styleMask.insert(.fullSizeContentView)
        // No window restoration: a window closed at quit would otherwise
        // stay closed at the next launch, regardless of `finishLaunching`.
        win.isRestorable = false

        if closeWindowOnAttach {
            closeWindowOnAttach = false
            // Not while SwiftUI is still installing the view.
            DispatchQueue.main.async { win.close() }
        }
    }

    /// The mixer window is open, not minimised, and at least partly
    /// visible — i.e. its meters are worth polling.
    var isMainWindowOnScreen: Bool {
        guard let win = mainWindow else { return false }
        return win.isVisible && !win.isMiniaturized && win.occlusionState.contains(.visible)
    }

    /// Bring the mixer window to the front, reopening it if it was closed.
    func showMainWindow() {
        closePanel()
        closeWindowOnAttach = false
        if let win = mainWindow, win.isVisible || win.isMiniaturized {
            if win.isMiniaturized { win.deminiaturize(nil) }
            win.makeKeyAndOrderFront(nil)
        } else {
            openWindowAction?(id: Self.mainWindowID)
        }
        // Accessory apps aren't activated by opening a window; without this
        // the mixer comes up behind whatever app is in front.
        NSApp.activate(ignoringOtherApps: true)
    }

    // MARK: - Menu bar panel

    func attachPanelWindow(_ win: NSWindow) {
        panelWindow = win
    }

    func isPanel(_ window: Any?) -> Bool { panelWindow != nil && window as? NSWindow === panelWindow }

    /// macOS closes the panel for a click elsewhere, but not when the app
    /// opens a window of its own.  Through its icon, which otherwise takes
    /// the next click for the one that closes it.
    func closePanel() {
        guard let panelWindow, panelWindow.isVisible else { return }
        func button(in view: NSView?) -> NSStatusBarButton? {
            view as? NSStatusBarButton ?? view?.subviews.lazy.compactMap(button(in:)).first
        }
        if let icon = NSApp.windows.lazy.compactMap({ button(in: $0.contentView) }).first(where: { $0.state == .on }) {
            icon.performClick(nil)
        } else {
            panelWindow.orderOut(nil)
        }
    }

    /// The menu bar panel is open — its meters are worth polling.
    var isPanelOnScreen: Bool {
        panelWindow?.isVisible ?? false
    }

    // MARK: - Settings window

    func attachSettingsWindow(_ win: NSWindow) {
        settingsWindow = win
    }

    /// Open Settings in front.  `openSettings` creates the window
    /// asynchronously, and from the menu bar panel the activation can lose
    /// to the panel closing — so activate, then front the window, on the
    /// next turn of the run loop.
    func showSettings(_ openSettings: OpenSettingsAction) {
        if UpdateChecker.shared.availableUpdate != nil { settingsSection = .updates }   // what the dot is about
        closePanel()
        openSettings()
        Task { @MainActor in
            NSApp.activate(ignoringOtherApps: true)
            self.settingsWindow?.makeKeyAndOrderFront(nil)
        }
    }

    // MARK: - Dock icon

    private func applyActivationPolicy() {
        // Usually flipped from the Settings window, possibly with the mixer
        // open too.
        let visible = [mainWindow, settingsWindow].compactMap { $0 }.filter(\.isVisible)
        NSApp.setActivationPolicy(showInDock ? .regular : .accessory)
        // Switching policy deactivates the app and can push its windows
        // behind others; put whatever was showing back in front, the
        // window the user was in (Settings) last so it ends up key.
        guard !visible.isEmpty else { return }
        Task { @MainActor in
            NSApp.activate(ignoringOtherApps: true)
            let ordered = visible.filter { $0 === self.mainWindow }
                + visible.filter { $0 !== self.mainWindow }
            for win in ordered { win.makeKeyAndOrderFront(nil) }
        }
    }

    // MARK: - Quit

    func quit() {
        NSApp.terminate(nil)
    }
}

/// Invisible view that reports the window hosting it to `AppController`.
struct WindowAccessor: NSViewRepresentable {
    let onAttach: @MainActor (NSWindow) -> Void

    func makeNSView(context: Context) -> NSView { TrackingView(onAttach: onAttach) }
    func updateNSView(_ nsView: NSView, context: Context) {}

    private final class TrackingView: NSView {
        let onAttach: @MainActor (NSWindow) -> Void

        init(onAttach: @escaping @MainActor (NSWindow) -> Void) {
            self.onAttach = onAttach
            super.init(frame: .zero)
        }
        required init?(coder: NSCoder) { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let window { onAttach(window) }
        }
    }
}

extension NSWindow {
    /// The page's own bar lies behind the title bar.  An empty compact
    /// toolbar makes that 40 pt high, with the window's buttons centred.
    /// Needed per window: SwiftUI builds a new one each time it's reopened.
    func styleAsMainWindow() {
        titlebarAppearsTransparent = true
        titleVisibility = .hidden
        if toolbar == nil { toolbar = NSToolbar(identifier: "main") }
        toolbarStyle = .unifiedCompact
    }
}
