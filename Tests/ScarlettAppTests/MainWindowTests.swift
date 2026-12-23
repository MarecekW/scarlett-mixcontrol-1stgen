import AppKit
import SwiftUI
import XCTest
import ScarlettCore
import ScarlettTestSupport
@testable import ScarlettApp

/// The page's bar lies behind the title bar, which must not take its clicks.
@MainActor
final class MainWindowTests: XCTestCase {
    func testButtonsBehindTheTitleBarGetClicks() throws {
        _ = NSApplication.shared
        let rig = TestRig(.scarlett18i8, reads: .zeroLevelsAndRouting)
        rig.connect()
        rig.state.userLoadStandardSetup()
        let app = AppController.shared
        app.page = .mixer
        defer { app.page = .mixer }

        let window = KeyWindow(contentRect: CGRect(x: 0, y: 0, width: 1000, height: 600),
                              styleMask: [.titled, .closable, .resizable, .miniaturizable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.styleAsMainWindow()
        window.contentView = NSHostingView(rootView: MainWindow(state: rig.state))
        window.setContentSize(CGSize(width: 1000, height: 600))
        window.setFrameOrigin(NSPoint(x: -20000, y: -20000))
        window.orderFrontRegardless()
        defer { window.close() }
        settle(window)

        // Every page scrolls, and none may reach under the title bar.
        for (page, x) in [(Page.routing, 305.0), (.device, 370), (.mixer, 243), (.device, 110)] {
            click(window, at: CGPoint(x: x, y: 20))
            XCTAssertEqual(app.page, page)
        }
    }

    private func click(_ window: NSWindow, at point: CGPoint) {
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let event = NSEvent.mouseEvent(
                with: type, location: CGPoint(x: point.x, y: window.frame.height - point.y), modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
                eventNumber: 0, clickCount: 1, pressure: 1)!
            NSApp.sendEvent(event)
            RunLoop.current.run(until: Date() + 0.03)
        }
        settle(window)
    }

    private func settle(_ window: NSWindow) {
        for _ in 0..<4 {
            RunLoop.current.run(until: Date() + 0.05)
            window.contentView?.layoutSubtreeIfNeeded()
        }
    }
}

private final class KeyWindow: NSWindow {
    override var canBecomeKey: Bool { true }
}
