import XCTest
import ScarlettCore
import ScarlettTestSupport
@testable import ScarlettApp

/// A `MixerState` on a fake interface with empty preferences of its own.
@MainActor
final class TestRig {
    private(set) var usb: FakeTransport
    let defaults: UserDefaults = MemoryDefaults()
    private(set) var profile: DeviceProfile
    private(set) var state: MixerState
    private let writesAllowed: Bool

    init(_ profile: DeviceProfile, reads: FakeTransport.Reads, writesAllowed: Bool = true) {
        usb = FakeTransport(reads: reads)
        self.profile = profile
        self.writesAllowed = writesAllowed
        state = MixerState(autoConnect: false, defaults: defaults) { _ in throw ScarlettError.queryInterface(0) }
        launch()
    }

    private func launch() {
        state = MixerState(autoConnect: false, defaults: defaults) { [unowned self] _ in
            ScarlettDevice(profile: profile, transport: usb, writesAllowed: writesAllowed)
        }
    }

    /// Unplug, and plug another one in.
    func swap(to profile: DeviceProfile, reads: FakeTransport.Reads) {
        state.disconnect(.waiting)
        usb = FakeTransport(reads: reads)
        self.profile = profile
    }

    func connect() {
        state.attemptConnect()
        state.finishSending()
    }

    /// Quit and start the app again.
    func relaunch() {
        state.finishSending()
        launch()
        usb.clearWrites()
        connect()
    }

    func assertHolds(_ setup: MixerSetup?, line: UInt = #line) {
        state.finishSending()
        guard let setup else { return XCTFail("no setup", line: line) }
        for (control, bytes) in setup.image(for: profile) {
            XCTAssertEqual(usb.stored(control), bytes, "\(control)", line: line)
        }
    }
}

/// Preferences that leave nothing on disk.
final class MemoryDefaults: UserDefaults {
    private var values: [String: Any] = [:]

    override func object(forKey key: String) -> Any? { values[key] }
    override func data(forKey key: String) -> Data? { values[key] as? Data }
    override func stringArray(forKey key: String) -> [String]? { values[key] as? [String] }
    override func integer(forKey key: String) -> Int { values[key] as? Int ?? 0 }
    override func bool(forKey key: String) -> Bool { values[key] as? Bool ?? false }
    override func set(_ value: Any?, forKey key: String) { values[key] = value }
    override func set(_ value: Int, forKey key: String) { values[key] = value }
    override func set(_ value: Bool, forKey key: String) { values[key] = value }
    override func removeObject(forKey key: String) { values[key] = nil }
    override func dictionaryRepresentation() -> [String: Any] { values }
}
