import SwiftUI

/// What faders, pans and other sliders have in common:
/// - drag moves the value from where it is, so a click never changes it;
///   with Shift it moves slower
/// - double-click or Option-click resets it
/// - Option-scroll changes it; plain scrolling is left to the window
/// - arrow keys and VoiceOver step it
struct Adjustable: ViewModifier {
    /// 0…1 along the control.
    @Binding var position: Double
    let axis: Axis
    let length: CGFloat
    let label: String
    let valueText: String
    /// Up or down one step; finer with Shift.
    let step: (_ direction: Double, _ isFine: Bool) -> Void
    let reset: () -> Void
    /// true when a drag or scroll begins, false when it's over: one undo step.
    let editing: (Bool) -> Void

    /// Kept apart from `position`, which may snap or round.
    @State private var drag: (position: Double, travelled: CGFloat)?
    @State private var scrollPosition: Double?
    @State private var scrollMonitor: Any?
    @State private var scrollEnd: Task<Void, Never>?

    func body(content: Content) -> some View {
        content
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 2).onChanged(dragged).onEnded { _ in endDrag() })
            .simultaneousGesture(TapGesture(count: 2).onEnded(resetOnce))
            .simultaneousGesture(TapGesture().modifiers(.option).onEnded(resetOnce))
            .onHover { $0 ? watchScrolling() : stopWatching() }
            .onDisappear {
                stopWatching()
                endDrag()
                endScroll()
            }
            .focusable()
            .onKeyPress(keys: [.upArrow, .rightArrow, .downArrow, .leftArrow], phases: [.down, .repeat]) { press in
                let isUp = press.key == .upArrow || press.key == .rightArrow
                stepOnce(isUp ? 1 : -1, isFine: press.modifiers.contains(.shift))
                return .handled
            }
            .accessibilityElement()
            .accessibilityLabel(label)
            .accessibilityValue(valueText)
            .accessibilityAdjustableAction { stepOnce($0 == .increment ? 1 : -1, isFine: false) }
    }

    private func resetOnce() {
        editing(true)
        reset()
        editing(false)
    }

    private func stepOnce(_ direction: Double, isFine: Bool) {
        editing(true)
        step(direction, isFine)
        editing(false)
    }

    private func endDrag() {
        guard drag != nil else { return }
        drag = nil
        editing(false)
    }

    private func dragged(_ gesture: DragGesture.Value) {
        if drag == nil {
            editing(true)
            drag = (position, 0)
        }
        guard let last = drag, length > 0 else { return }
        let travelled = axis == .vertical ? -gesture.translation.height : gesture.translation.width
        let speed = NSEvent.modifierFlags.contains(.shift) ? 0.2 : 1
        let new = last.position + (travelled - last.travelled) / length * speed
        drag = (min(max(new, 0), 1), travelled)
        position = drag!.position
    }

    // MARK: - Scrolling

    private func watchScrolling() {
        guard scrollMonitor == nil else { return }
        scrollMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { event in
            guard event.modifierFlags.contains(.option) else { return event }
            scrolled(by: event.scrollingDeltaY / (event.hasPreciseScrollingDeltas ? 400 : 40))
            return nil
        }
    }

    private func stopWatching() {
        if let scrollMonitor { NSEvent.removeMonitor(scrollMonitor) }
        scrollMonitor = nil
    }

    private func scrolled(by distance: Double) {
        if scrollPosition == nil { editing(true) }
        let new = min(max((scrollPosition ?? position) + distance, 0), 1)
        scrollPosition = new
        position = new
        scrollEnd?.cancel()
        scrollEnd = Task {
            try? await Task.sleep(for: .milliseconds(400))
            if !Task.isCancelled { endScroll() }
        }
    }

    private func endScroll() {
        scrollEnd?.cancel()
        guard scrollPosition != nil else { return }
        scrollPosition = nil
        editing(false)
    }
}
