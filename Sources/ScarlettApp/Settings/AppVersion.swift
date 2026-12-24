import Foundation

/// "0.3.0", or "0.3.0-beta.2", which comes before it.
struct AppVersion: Comparable {
    private let numbers: [Int]
    /// ["beta", "2"]
    private let preRelease: [String]

    /// As in a release's tag, or a local build's `git describe`:
    /// "0.2.1-9-gabc1234-dirty" counts as 0.2.1.  nil for "dev".
    init?(_ text: String) {
        let text = text.replacingOccurrences(of: "^v|(-[0-9]+-g[0-9a-f]+)?(-dirty)?$", with: "", options: .regularExpression)
        let parts = text.split(separator: "-", maxSplits: 1)
        let numbers = (parts.first ?? "").split(separator: ".", omittingEmptySubsequences: false).map { Int($0) }
        guard !numbers.isEmpty, !numbers.contains(nil) else { return nil }
        self.numbers = numbers.compactMap { $0 }
        preRelease = parts.count > 1 ? parts[1].split(separator: ".").map(String.init) : []
    }

    var isPreRelease: Bool { !preRelease.isEmpty }

    static func == (a: AppVersion, b: AppVersion) -> Bool { !(a < b) && !(b < a) }

    static func < (a: AppVersion, b: AppVersion) -> Bool {
        for index in 0..<max(a.numbers.count, b.numbers.count) {
            let x = index < a.numbers.count ? a.numbers[index] : 0, y = index < b.numbers.count ? b.numbers[index] : 0
            if x != y { return x < y }
        }
        guard a.isPreRelease, b.isPreRelease else { return a.isPreRelease && !b.isPreRelease }
        for (x, y) in zip(a.preRelease, b.preRelease) where x != y {
            if let x = Int(x), let y = Int(y) { return x < y }
            return x < y
        }
        return a.preRelease.count < b.preRelease.count
    }
}
