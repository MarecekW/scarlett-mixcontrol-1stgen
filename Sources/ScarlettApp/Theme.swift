import SwiftUI

enum AppInfo {
    /// Read from the bundle's `CFBundleShortVersionString` (set by
    /// `scripts/make-app.sh` from the git tag) so the displayed version can't
    /// drift from the actual release. Falls back to "dev" when run without a
    /// bundle (e.g. `swift run`).
    static let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "dev"
    /// `version` for display: "v0.2.1", but plain "dev" rather than "vdev".
    static var displayVersion: String {
        version.first?.isNumber == true ? "v\(version)" : version
    }
    /// Only the released app (`make-app.sh` without `--dev`) changes the
    /// interface.  Anything else just reads, unless it's started with
    /// `SCARLETT_ALLOW_WRITES=1`: it has preferences of its own, and
    /// connecting would push those over the real setup.
    static let interfaceWritesAllowed = Bundle.main.bundleIdentifier == "dev.marekkramar.ScarlettMixControl"
        || ProcessInfo.processInfo.environment["SCARLETT_ALLOW_WRITES"] == "1"
    static let repositoryURL = URL(string: "https://github.com/MarecekW/scarlett-mixcontrol-1stgen")!
}

/// Colours of the old pages and panel; `Palette` replaces them.
enum Theme {
    /// Main window background (~#171717).
    static let background = Color(white: 0.09)

    /// Card / panel background — the strip / section surfaces (~#222).
    static let panel = Color(white: 0.14)

    /// Slightly lifted surface — used for hover / focused / selected (~#2c2c2c).
    static let panelRaised = Color(white: 0.18)

    /// Subtle divider line.
    static let divider = Color(white: 0.22)

    /// Primary text.
    static let textPrimary = Color(white: 0.95)

    /// Secondary / caption text.
    static let textSecondary = Color(white: 0.55)

    /// Mute buttons (and muted level readouts) when engaged — red, like the
    /// 18i20's own front-panel MUTE light.
    static let muteActive = Color(red: 0.88, green: 0.26, blue: 0.24)

    /// Solo button when engaged.
    static let soloActive = Color(red: 0.95, green: 0.70, blue: 0.25)

    /// Fader knob highlight.
    static let faderKnob = Color(white: 0.78)
    static let faderKnobShadow = Color.black.opacity(0.5)
    static let faderTrack = Color(white: 0.06)
    static let faderTrackFill = Color(white: 0.32)
    /// Background of numeric readout fields (fader level, max peak).
    static let readoutField = Color(white: 0.11)

    /// Meter gradient stops.
    static let meterLow = Color(red: 0.30, green: 0.80, blue: 0.40)
    static let meterMid = Color(red: 0.95, green: 0.80, blue: 0.20)
    static let meterHigh = Color(red: 0.95, green: 0.30, blue: 0.25)

    /// Status colours for confirmations ("Saved"), failures and destructive
    /// actions — the meter's green and red.
    static let success = meterLow
    static let failure = meterHigh
    /// Opacity of a status colour used as a pill fill behind status text.
    static let statusFillOpacity: Double = 0.25
}
