import AppKit
import SwiftUI
import XCTest
import ScarlettCore
import ScarlettTestSupport
@testable import ScarlettApp

/// Clicks and keys in a real window, off screen.
@MainActor
final class MainWindowTests: XCTestCase {
    private var rig: TestRig!
    private var window: NSWindow!
    private var state: MixerState { rig.state }
    private var channel1Name: CGPoint { point(250, 578) }
    private var channel1Level: CGPoint { point(237, 537) }

    override func setUp() async throws {
        _ = NSApplication.shared
        UserDefaults.standard.removeObject(forKey: "scarlett.window.showsChannelList.v1")
        rig = TestRig(.scarlett18i8, reads: .zeroLevelsAndRouting)
        rig.connect()
        state.userLoadStandardSetup()
        AppController.shared.page = .mixer
        let size = CGSize(width: 1180, height: 600)
        window = KeyWindow(contentRect: CGRect(origin: .zero, size: size),
                           styleMask: [.titled, .closable, .resizable, .miniaturizable, .fullSizeContentView],
                           backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.styleAsMainWindow()
        window.contentView = NSHostingView(rootView: MainWindow(state: state))
        window.setContentSize(size)
        window.setFrameOrigin(NSPoint(x: -20000, y: -20000))
        window.makeKeyAndOrderFront(nil)
        settle()
    }

    override func tearDown() async throws {
        window.close()
        AppController.shared.page = .mixer
    }

    /// The page's bar lies behind the title bar, which must not take its
    /// clicks, and neither may a page that scrolls.
    func testButtonsBehindTheTitleBarGetClicks() {
        for (page, x) in [(Page.routing, 305.0), (.device, 370), (.mixer, 243), (.device, 110)] {
            click(point(x, 20))
            XCTAssertEqual(AppController.shared.page, page)
        }
    }

    func testKeysWorkOnTheMixerAgainAfterANameIsTyped() {
        click(channel1Name, count: 2)
        type("Vocal")
        press("\r", 36)
        XCTAssertEqual(state.setup?.channels[0].name, "Vocal")
        press("m", 46)
        XCTAssertEqual(state.setup?[0, 0].isMuted, true)
        XCTAssertEqual(state.setup?.channels[0].name, "Vocal")
    }

    func testDoubleClickEditsTheNameOfASelectedChannelToo() {
        click(channel1Name)
        XCTAssertFalse(window.firstResponder is NSText)
        click(channel1Name, count: 2)
        XCTAssertEqual(state.selection, [0])
        XCTAssertTrue(window.firstResponder is NSText)
    }

    func testLookingAtALongNameKeepsIt() {
        let name = " A name from before there was a limit "
        state.edit { $0.channels[0].name = name }
        click(channel1Name, count: 2)
        press("\r", 36)
        click(channel1Name)
        XCTAssertEqual(state.selection, [])
        XCTAssertEqual(state.setup?.channels[0].name, name)
    }

    func testATypedLevelStaysInItsMix() {
        click(channel1Level)
        type("-20")
        click(point(426, 64))   // the second mix
        XCTAssertEqual(state.selectedMix, 2)
        click(channel1Name)
        XCTAssertEqual(state.setup?[0, 0].level, -20)
        XCTAssertEqual(state.setup?[0, 2].level, 0)
    }

    func testATypedLevelIsKeptWhenThePageChanges() {
        click(channel1Level)
        type("-9")
        AppController.shared.page = .device
        settle()
        XCTAssertEqual(state.setup?[0, 0].level, -9)
    }

    // MARK: - Input

    /// From the top left.
    private func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: 600 - y) }

    private func click(_ point: CGPoint, count: Int = 1) {
        for clickCount in 1...count {
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                send(NSEvent.mouseEvent(
                    with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: clickCount, pressure: 1))
            }
        }
        settle()
    }

    private func press(_ key: String, _ code: UInt16) {
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            send(NSEvent.keyEvent(
                with: type, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, characters: key, charactersIgnoringModifiers: key,
                isARepeat: false, keyCode: code))
        }
        settle()
    }

    private func type(_ text: String) {
        guard let editor = window.firstResponder as? NSTextView else { return XCTFail("nothing to type in") }
        editor.insertText(text, replacementRange: editor.selectedRange())
        settle()
    }

    /// Through the queue, so that `NSApp.currentEvent` is set.
    private func send(_ event: NSEvent?) {
        guard let event else { return XCTFail("no event") }
        NSApp.postEvent(event, atStart: false)
        while let next = NSApp.nextEvent(matching: [.leftMouseDown, .leftMouseUp, .keyDown, .keyUp],
                                         until: Date() + 0.02, inMode: .default, dequeue: true) {
            NSApp.sendEvent(next)
        }
        RunLoop.current.run(until: Date() + 0.03)
    }

    private func settle() {
        for _ in 0..<5 {
            RunLoop.current.run(until: Date() + 0.04)
            window.contentView?.layoutSubtreeIfNeeded()
        }
    }
}

/// Key without the test being the active app.
private final class KeyWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var isKeyWindow: Bool { true }
}
