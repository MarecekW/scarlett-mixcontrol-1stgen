import AppKit
import SwiftUI
import XCTest
import ScarlettCore
import ScarlettTestSupport
@testable import ScarlettApp

@MainActor
final class PanelTests: XCTestCase {
    /// Otherwise a control in the panel would change channels that only the
    /// mixer window shows.
    func testOpeningThePanelClearsTheSelection() {
        _ = NSApplication.shared
        let rig = TestRig(.scarlett18i8, reads: .zeroLevelsAndRouting)
        rig.connect()
        rig.state.userLoadStandardSetup()
        rig.state.pinnedChannels = [0]
        let panel = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 400, height: 350), styleMask: .borderless,
                             backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        panel.contentView = NSHostingView(rootView: MenuBarPanel(state: rig.state))
        RunLoop.current.run(until: Date() + 0.2)

        rig.state.selection = [0, 1, 2]
        NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: NSWindow())
        XCTAssertEqual(rig.state.selection, [0, 1, 2])   // another window
        NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: panel)
        XCTAssertEqual(rig.state.selection, [])
        panel.close()
    }
}
