import AppKit

enum AppInfo {
    /// `swift run` and tests have no bundle.
    static let isBundled = Bundle.main.bundleURL.pathExtension == "app"
    /// Read from the bundle's `CFBundleShortVersionString` (set by
    /// `scripts/make-app.sh` from the git tag) so the displayed version can't
    /// drift from the actual release. Falls back to "dev" when run without a
    /// bundle (e.g. `swift run`).
    static let version = !isBundled ? "dev" : Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "dev"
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
    static let logo: NSImage? = {
        #if DEBUG
        if !isBundled {
            let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            return NSImage(contentsOf: folder.appendingPathComponent("Resources/AppIcon.png"))
        }
        #endif
        return Bundle.main.image(forResource: "AppIcon")
    }()
    static let repositoryURL = URL(string: "https://github.com/MarecekW/scarlett-mixcontrol-1stgen")!
}
