import AppKit
import SwiftUI

/// The status item's icon: the mixer glyph, a slashed speaker while Mute
/// all is on, dimmed while no device is connected, and with a dot when
/// there's an update.  Also hands SwiftUI's
/// `openWindow` to `AppController`: while shown, the label exists for the
/// app's whole lifetime, unlike the mixer window or the panel.  (With the
/// icon hidden, the mixer view hands it over instead.)
@MainActor
struct MenuBarIcon: View {
    @Bindable var state: MixerState
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Image(nsImage: Self.image(
            symbol: state.isConnected && state.masterMuted ? "speaker.slash.fill" : "slider.vertical.3",
            dimmed: !state.isConnected,
            hasUpdate: UpdateChecker.shared.availableUpdate != nil
        ))
        .onAppear { AppController.shared.openWindowAction = openWindow }
    }

    /// The menu bar renders only an image's alpha (template images), so
    /// SwiftUI's `.opacity` has no effect there; dimming has to be baked
    /// into the image itself.
    private static func image(symbol: String, dimmed: Bool, hasUpdate: Bool) -> NSImage {
        // Semibold: at regular weight the thin slider strokes look grey
        // beside the system's own status icons.
        let config = NSImage.SymbolConfiguration(pointSize: 14, weight: .semibold)
        guard let base = NSImage(systemSymbolName: symbol, accessibilityDescription: "Scarlett MixControl")?
            .withSymbolConfiguration(config) else { return NSImage() }
        guard dimmed || hasUpdate else {
            base.isTemplate = true
            return base
        }
        let image = NSImage(size: base.size, flipped: false) { rect in
            base.draw(in: rect, from: .zero, operation: .sourceOver, fraction: dimmed ? 0.4 : 1)
            guard hasUpdate else { return true }
            // Part of the template too, so not red, with a gap around it.
            let dot = NSRect(x: rect.maxX - 5, y: rect.maxY - 5, width: 5, height: 5)
            NSGraphicsContext.current?.compositingOperation = .clear
            NSBezierPath(ovalIn: dot.insetBy(dx: -1.25, dy: -1.25)).fill()
            NSGraphicsContext.current?.compositingOperation = .sourceOver
            NSBezierPath(ovalIn: dot).fill()
            return true
        }
        image.isTemplate = true
        // Keep the symbol's metrics so the icon doesn't shift when it dims.
        image.alignmentRect = base.alignmentRect
        image.accessibilityDescription = base.accessibilityDescription
        return image
    }
}
