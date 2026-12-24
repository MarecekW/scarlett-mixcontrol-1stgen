import SwiftUI

/// What faders, pans and other sliders have in common:
/// - drag moves the value from where it is, so a click never changes it;
///   with Shift it moves slower
/// - double-click or Option-click resets it
/// - Option-scroll changes it; plain scrolling is left to the window
/// - arrow keys step it once it has been clicked, VoiceOver at any time
struct Adjustable: ViewModifier {
    /// 0…1 along the control.
    @Binding var position: Double
    let axis: Axis
    let length: CGFloat
    /// Two ends that move apart from the middle: dragging out is more.
    var isTwoSided = false
    let label: String
    let valueText: String
    /// Up or down one step; finer with Shift.
    let step: (_ direction: Double, _ isFine: Bool) -> Void
    let reset: () -> Void
    /// true when a drag, scroll or run of key presses begins, false when it's
    /// over: one undo step.
    let editing: (Bool) -> Void

    /// Kept apart from `position`, which may snap or round.
    @State private var drag: (position: Double, travelled: CGFloat, direction: CGFloat)?
    /// Goes back to false when a drag ends in any way, also when it's cancelled.
    @GestureState private var isDragging = false
    @State private var scrollPosition: Double?
    @State private var scrollMonitor: Any?
    @FocusState private var isFocused: Bool
    /// Only someone who got here with Tab needs the ring.
    @State private var wasClicked = false
    /// Ends a scroll or run of key presses.
    @State private var runEnd: Task<Void, Never>?

    func body(content: Content) -> some View {
        content
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 2)
                .updating($isDragging) { _, isDragging, _ in isDragging = true }
                .onChanged(dragged).onEnded { _ in endDrag() })
            .onChange(of: isDragging) { if !isDragging { endDrag() } }
            .simultaneousGesture(TapGesture().onEnded(focus))
            .simultaneousGesture(TapGesture(count: 2).onEnded(reset))
            .simultaneousGesture(TapGesture().modifiers(.option).onEnded(reset))
            .onHover { $0 ? watchScrolling() : stopWatching() }
            .onDisappear {
                stopWatching()
                endDrag()
                endRun()
            }
            .focusable().focused($isFocused).focusEffectDisabled(wasClicked)
            .onChange(of: isFocused) { if !isFocused { wasClicked = false } }
            .onKeyPress(keys: [.upArrow, .rightArrow, .downArrow, .leftArrow], phases: [.down, .repeat]) { press in
                let isUp = press.key == .upArrow || press.key == .rightArrow
                inRun { step(isUp ? 1 : -1, press.modifiers.contains(.shift)) }
                return .handled
            }
            .help("\(label): \(valueText)\nDouble-click to reset, Shift for finer steps, Option-scroll to change")
            .accessibilityElement()
            .accessibilityLabel(label)
            .accessibilityValue(valueText)
            .accessibilityAdjustableAction { direction in
                inRun { step(direction == .increment ? 1 : -1, false) }
            }
    }

    /// Not by itself: the mixer around it would take the click.
    private func focus() {
        wasClicked = true
        isFocused = true
    }

    private func endDrag() {
        guard drag != nil else { return }
        drag = nil
        editing(false)
    }

    private func dragged(_ gesture: DragGesture.Value) {
        if drag == nil {
            focus()
            editing(true)
            let isLeftEnd = isTwoSided && Self.isLeftEnd(start: gesture.startLocation.x, moved: gesture.translation.width,
                                                         middle: length, position: position)
            drag = (position, 0, isLeftEnd ? -1 : 1)
        }
        guard let last = drag, length > 0 else { return }
        let travelled = axis == .vertical ? -gesture.translation.height : gesture.translation.width * last.direction
        let speed = NSEvent.modifierFlags.contains(.shift) ? 0.2 : 1
        let new = last.position + (travelled - last.travelled) / length * speed
        drag = (min(max(new, 0), 1), travelled, last.direction)
        position = drag!.position
    }

    /// Which end of a two-sided control a drag takes.  Closed, both are in the
    /// middle, so it's the one on the side the drag goes to.
    static func isLeftEnd(start: CGFloat, moved: CGFloat, middle: CGFloat, position: Double) -> Bool {
        position == 0 ? moved < 0 : start < middle
    }

    // MARK: - Scrolling

    private func watchScrolling() {
        guard scrollMonitor == nil else { return }
        scrollMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { event in
            guard event.modifierFlags.contains(.option) else { return event }
            // Only what the fingers do; the momentum after them could reach
            // the next fader.
            if event.momentumPhase.isEmpty { scrolled(event) }
            return nil
        }
    }

    private func stopWatching() {
        if let scrollMonitor { NSEvent.removeMonitor(scrollMonitor) }
        scrollMonitor = nil
    }

    /// Up is more, whichever way the window scrolls.
    private func scrolled(_ event: NSEvent) {
        let isFine = event.modifierFlags.contains(.shift)
        // With Shift, macOS turns a mouse wheel sideways.
        let delta = isFine && event.scrollingDeltaY == 0 ? event.scrollingDeltaX : event.scrollingDeltaY
        let up = event.isDirectionInvertedFromDevice ? -delta : delta
        guard up != 0 else { return }
        let distance = up / (event.hasPreciseScrollingDeltas ? 400 : 40) * (isFine ? 0.2 : 1)
        inRun {
            let new = min(max((scrollPosition ?? position) + distance, 0), 1)
            scrollPosition = new
            position = new
        }
    }

    // MARK: - Runs of small changes

    private func inRun(_ change: () -> Void) {
        if runEnd == nil { editing(true) }
        change()
        runEnd?.cancel()
        runEnd = Task {
            try? await Task.sleep(for: .milliseconds(300))
            if !Task.isCancelled { endRun() }
        }
    }

    private func endRun() {
        guard let end = runEnd else { return }
        end.cancel()
        runEnd = nil
        scrollPosition = nil
        editing(false)
    }
}
