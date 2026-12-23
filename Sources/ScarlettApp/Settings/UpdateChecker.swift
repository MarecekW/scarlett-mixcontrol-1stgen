import Foundation
import Observation

/// Looks for a newer release on GitHub: one small request at launch and
/// every few hours after, unless that's turned off.  Nothing is downloaded or
/// installed.
@MainActor
@Observable
final class UpdateChecker {
    static let shared = UpdateChecker()

    struct Release: Decodable, Equatable {
        let tag: String
        let page: URL
        let isPreRelease: Bool
        let isDraft: Bool

        enum CodingKeys: String, CodingKey {
            case tag = "tag_name", page = "html_url", isPreRelease = "prerelease", isDraft = "draft"
        }

        var version: AppVersion? { AppVersion(tag) }
    }

    enum Status { case idle, checking, done, failed }
    private(set) var status = Status.idle
    private var releases: [Release] = []

    var checksAutomatically: Bool {
        didSet {
            defaults.set(checksAutomatically, forKey: Self.automaticKey)
            checkIfNeeded()
        }
    }
    /// At first only for someone who already runs a beta.
    var includesBetas: Bool {
        didSet { defaults.set(includesBetas, forKey: Self.betasKey) }
    }

    /// nil for a development build, which never has an update.
    let installed: AppVersion?
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let fetch: () async throws -> Data
    @ObservationIgnored private var lastCheck: Date?

    private static let automaticKey = "scarlett.app.checksForUpdates.v1"
    private static let betasKey = "scarlett.app.includesBetas.v1"
    private static let interval: TimeInterval = 6 * 60 * 60

    init(installed: AppVersion? = AppVersion(AppInfo.version), defaults: UserDefaults = .standard,
         fetch: @escaping () async throws -> Data = UpdateChecker.fetchReleases) {
        self.installed = installed
        self.defaults = defaults
        self.fetch = fetch
        checksAutomatically = defaults.object(forKey: Self.automaticKey) as? Bool ?? true
        includesBetas = defaults.object(forKey: Self.betasKey) as? Bool ?? (installed?.isPreRelease == true)
    }

    /// The newest release, if it's newer than this one.
    var availableUpdate: Release? {
        guard let installed else { return nil }
        let candidates = releases.compactMap { release in release.version.map { (release, $0) } }
            .filter { release, version in version > installed && !release.isDraft && (includesBetas || !release.isPreRelease) }
        return candidates.max { $0.1 < $1.1 }?.0
    }

    /// The app can sit in the menu bar for days.
    func startPeriodicChecks() {
        Task {
            while true {
                checkIfNeeded()
                // Often, so that one that failed offline is soon made up for.
                try? await Task.sleep(for: .seconds(10 * 60))
            }
        }
    }

    /// Unless that's turned off or was done recently.
    func checkIfNeeded() {
        guard installed != nil, checksAutomatically, lastCheck.map({ Date().timeIntervalSince($0) > Self.interval }) ?? true else { return }
        Task { await check() }
    }

    func check() async {
        guard status != .checking else { return }
        status = .checking
        do {
            releases = try JSONDecoder().decode([Release].self, from: await fetch())
            lastCheck = Date()
            status = .done
        } catch {
            status = .failed   // offline; what was found before still counts
        }
    }

    private static func fetchReleases() async throws -> Data {
        var request = URLRequest(url: URL(
            string: "https://api.github.com/repos/MarecekW/scarlett-mixcontrol-1stgen/releases?per_page=30")!)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return data
    }
}
