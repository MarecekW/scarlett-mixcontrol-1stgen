import XCTest
@testable import ScarlettApp

@MainActor
final class UpdateTests: XCTestCase {
    func testVersionOrder() throws {
        let ordered = ["0.2.1", "0.2.2", "0.3.0-alpha.9", "0.3.0-beta.1", "0.3.0-beta.2", "0.3.0-beta.10", "0.3.0-rc.1", "0.3.0", "0.10"]
            .map { AppVersion($0) }
        for (lower, higher) in zip(ordered, ordered.dropFirst()) {
            XCTAssertLessThan(try XCTUnwrap(lower), try XCTUnwrap(higher))
        }
    }

    func testBuildsAfterATagCountAsIt() {
        XCTAssertEqual(AppVersion("v0.3.0-beta.1-12-gabc1234-dirty"), AppVersion("0.3.0-beta.1"))
        XCTAssertEqual(AppVersion("v0.2.1-9-gabc1234"), AppVersion("0.2.1"))
        XCTAssertEqual(AppVersion("0.2.1-dirty"), AppVersion("0.2.1"))
        XCTAssertNil(AppVersion("dev"))
        XCTAssertNil(AppVersion(""))
    }

    private func checker(_ installed: String, defaults: UserDefaults = MemoryDefaults(),
                         fetch: @escaping () async throws -> Data = { UpdateTests.releases }) -> UpdateChecker {
        UpdateChecker(installed: AppVersion(installed), defaults: defaults, fetch: fetch)
    }

    nonisolated private static let releases = Data("""
        [{"tag_name": "v0.4.0", "html_url": "https://example.com/4", "prerelease": false, "draft": true},
         {"tag_name": "v0.3.1-beta.1", "html_url": "https://example.com/b", "prerelease": true, "draft": false},
         {"tag_name": "nightly", "html_url": "https://example.com/n", "prerelease": false, "draft": false},
         {"tag_name": "v0.2.2", "html_url": "https://example.com/2", "prerelease": false, "draft": false},
         {"tag_name": "v0.3.0", "html_url": "https://example.com/3", "prerelease": false, "draft": false}]
        """.utf8)

    func testBetasAreOfferedOnlyOnRequest() async {
        let updates = checker("0.2.2")
        await updates.check()
        XCTAssertEqual(updates.availableUpdate?.tag, "v0.3.0")
        updates.includesBetas = true
        XCTAssertEqual(updates.availableUpdate?.tag, "v0.3.1-beta.1")
    }

    func testABetaIsOfferedTheNextOnes() async {
        let updates = checker("0.3.0-beta.2")
        XCTAssertTrue(updates.includesBetas)
        await updates.check()
        XCTAssertEqual(updates.availableUpdate?.tag, "v0.3.1-beta.1")
        updates.includesBetas = false
        XCTAssertEqual(updates.availableUpdate?.tag, "v0.3.0")
    }

    func testNothingNewer() async {
        for version in ["0.3.0", "dev"] {
            let updates = checker(version)
            await updates.check()
            XCTAssertNil(updates.availableUpdate)
            XCTAssertEqual(updates.status, .done)
        }
    }

    func testChoicesAreKept() {
        let defaults = MemoryDefaults()
        let updates = checker("0.3.0", defaults: defaults)
        updates.checksAutomatically = false
        updates.includesBetas = true
        let next = checker("0.3.0", defaults: defaults)
        XCTAssertFalse(next.checksAutomatically)
        XCTAssertTrue(next.includesBetas)
    }

    func testADevelopmentBuildAsksNothingByItself() async throws {
        let updates = checker("dev")
        updates.checkIfNeeded()
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertEqual(updates.status, .idle)
    }

    func testNoAutomaticCheckWhileThatsOff() async throws {
        let defaults = MemoryDefaults()
        defaults.set(false, forKey: "scarlett.app.checksForUpdates.v1")
        let updates = checker("0.2.2", defaults: defaults)
        updates.checkIfNeeded()
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertEqual(updates.status, .idle)
    }

    func testAFailedCheckKeepsWhatWasFound() async {
        var isOnline = true
        let updates = checker("0.2.2") {
            guard isOnline else { throw URLError(.notConnectedToInternet) }
            return Self.releases
        }
        await updates.check()
        isOnline = false
        await updates.check()
        XCTAssertEqual(updates.status, .failed)
        XCTAssertEqual(updates.availableUpdate?.tag, "v0.3.0")
    }
}
