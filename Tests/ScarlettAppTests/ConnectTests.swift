import XCTest
import ScarlettCore
import ScarlettTestSupport
@testable import ScarlettApp

/// A `MixerState` on a fake interface with empty preferences of its own.
@MainActor
final class TestRig {
    let usb: FakeTransport
    let defaults: UserDefaults
    let state: MixerState
    private let suite = "scarlett.tests.\(UUID().uuidString)"

    init(_ profile: DeviceProfile, reads: FakeTransport.Reads, writesAllowed: Bool = true) {
        let usb = FakeTransport(reads: reads)
        self.usb = usb
        defaults = UserDefaults(suiteName: suite)!
        state = MixerState(autoConnect: false, defaults: defaults) {
            ScarlettDevice(profile: profile, transport: usb, writesAllowed: writesAllowed)
        }
    }

    func connect() {
        state.attemptConnect()
        state.waitForWrites()
    }

    deinit { UserDefaults.standard.removePersistentDomain(forName: suite) }
}

@MainActor
final class ConnectTests: XCTestCase {
    func testEveryModelConnects() {
        for profile in DeviceProfile.supported {
            let rig = TestRig(profile, reads: .real)
            rig.connect()
            XCTAssertEqual(rig.state.connection, .connected, profile.displayName)
            XCTAssertEqual(rig.state.profile.productID, profile.productID)
        }
    }

    func testAReadOnlyBuildSendsNothing() {
        for profile in DeviceProfile.supported {
            let rig = TestRig(profile, reads: .zeroLevelsAndRouting, writesAllowed: false)
            rig.connect()
            rig.state.userResetRoutingAndMatrix()
            rig.state.waitForWrites()
            XCTAssertTrue(rig.usb.writes.isEmpty, profile.displayName)
        }
    }
}
