import Observation
import ServiceManagement

/// Launch at login via `SMAppService.mainApp` — registers this app bundle
/// as a login item (macOS 13+; listed under System Settings → General →
/// Login Items).
@MainActor
@Observable
final class LoginItem {
    private(set) var status: SMAppService.Status = .notRegistered
    private var error: String?

    /// Login items need a real app bundle; `swift run` has none.
    static var isAvailable: Bool { Bundle.main.bundleURL.pathExtension == "app" }

    // No status read here: `@State`'s initial value is built every time the
    // App's `body` builds `SettingsView`, and the read is a blocking XPC
    // call.  The view refreshes on appear instead.

    func refresh() {
        guard Self.isAvailable else { return }
        status = SMAppService.mainApp.status
    }

    /// On, or on but waiting for the user's approval in System Settings.
    var isEnabled: Bool { status == .enabled || status == .requiresApproval }
    var needsApproval: Bool { status == .requiresApproval }

    var note: String? {
        if !Self.isAvailable { return "Available when running the bundled app." }
        if let error { return error }
        if needsApproval { return "Waiting for approval in System Settings → General → Login Items." }
        return nil
    }

    func setEnabled(_ on: Bool) {
        error = nil
        do {
            if on {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            self.error = "Couldn't \(on ? "turn on" : "turn off") launch at login: \(error.localizedDescription)"
        }
        refresh()
    }
}
