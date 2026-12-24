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
        for (page, x) in [(Page.allMixes, 317.0), (.routing, 390), (.device, 452), (.mixer, 255), (.device, 110)] {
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

    func testStripsStopAtTheEndsWhenScrolling() {
        func scrollViews(in view: NSView) -> [NSScrollView] {
            ((view as? NSScrollView).map { [$0] } ?? []) + view.subviews.flatMap(scrollViews)
        }
        window.setContentSize(CGSize(width: 700, height: 600))
        settle()
        let strips = scrollViews(in: window.contentView!).filter { ($0.documentView?.frame.height ?? 0) > 300 && $0.frame.minX >= 0
            && ($0.documentView?.frame.width ?? 0) > $0.frame.width }
        XCTAssertFalse(strips.isEmpty)
        for view in strips { XCTAssertEqual(view.horizontalScrollElasticity, .none) }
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

    /// With a double-click, as a single simulated one doesn't get to gestures.
    func testArrowKeysOnAClickedFader() {
        state.edit { $0[0, 0].level = -10 }
        settle()
        state.selection = [1]
        settle()
        click(CGPoint(x: channel1Level.x - 4, y: channel1Level.y + 150), count: 2)
        XCTAssertEqual(state.setup?[0, 0].level, 0)
        press("\u{F701}", 125)
        XCTAssertEqual(state.setup?[0, 0].level, -1)
        press("\u{F700}", 126)
        XCTAssertEqual(state.setup?[0, 0].level, 0)
        press("m", 46)   // still goes to the mixer
        XCTAssertEqual(state.setup?[1, 0].isMuted, true)
    }

    func testATypedLevelIsKeptWhenThePageChanges() {
        click(channel1Level)
        type("-9")
        AppController.shared.page = .device
        settle()
        XCTAssertEqual(state.setup?[0, 0].level, -9)
    }

    // SwiftUI ignores drags that don't come from a real mouse, so bars and
    // faders can't be moved here.
    func testMutesAndHeadingsInAllMixes() {
        show(.allMixes)
        click(point(412, 91))
        XCTAssertEqual(state.setup?[0, 0].isMuted, true)
        XCTAssertEqual(state.setup?[0, 2].isMuted, false)
        state.undo()
        XCTAssertEqual(state.setup?[0, 0].isMuted, false)
        click(point(560, 63))   // the second mix
        XCTAssertEqual(AppController.shared.page, .mixer)
        XCTAssertEqual(state.selectedMix, 2)
    }

    func testSplittingAnOutputAndJoiningItAgain() {
        show(.routing)
        let split = point(482, 98)
        click(split)
        XCTAssertEqual(state.setup?.outputs[1], .m2)   // only shows both sides
        click(split)
        state.edit { $0.outputs[1] = .analog1 }
        settle()
        click(split)
        XCTAssertEqual([state.setup?.outputs[0], state.setup?.outputs[1]], [.m1, .m2])
        click(point(80, 98))
        XCTAssertEqual(AppController.shared.page, .mixer)
    }

    func testClickingNewerFirmwareExplainsIt() {
        show(.device)
        XCTAssertNil(window.childWindows?.first)
        click(point(245, 125))
        XCTAssertNotNil(window.childWindows?.first)
    }

    // MARK: - Input

    private func show(_ page: Page) {
        AppController.shared.page = page
        settle()
    }

    private func mouseEvent(_ type: NSEvent.EventType, _ location: CGPoint, clickCount: Int = 1) -> NSEvent {
        NSEvent.mouseEvent(
            with: type, location: location, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: clickCount, pressure: 1)!
    }

    /// From the top left.
    private func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: 600 - y) }

    private func click(_ point: CGPoint, count: Int = 1) {
        for clickCount in 1...count {
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                send(mouseEvent(type, point, clickCount: clickCount))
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
    /// Stays off screen: macOS would move it back into view.
    override func constrainFrameRect(_ frame: NSRect, to screen: NSScreen?) -> NSRect { frame }
}
