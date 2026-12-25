import AppKit
import SwiftUI
import ScarlettCore

/// What the volume keys changed, drawn over macOS's own volume bar.  That one
/// always appears too, but can't show or move the Scarlett's level.
@MainActor
struct VolumeBar: View {
    static let size = CGSize(width: 340, height: 84)
    let state: MixerState
    let pair: MixerState.OutputPair
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let db = state.pairAtten(leftWValue: pair.outputs[0].wValue)
        let position = LevelScale.output.position(of: db)
        let isMuted = state.isMutedElsewhere(pair) || state.isMuted(pair)
        let isSilent = isMuted || position == 0
        HStack(spacing: 14) {
            Image(systemName: isSilent ? "speaker.slash.fill" : "speaker.wave.3.fill", variableValue: position)
                .font(.system(size: 22))
                .foregroundStyle((isMuted ? Palette.muteText : Palette.white).color)
                .offset(x: isSilent ? 2 : 0)   // so that the speaker itself stays put
                .frame(width: 34, alignment: .leading)
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 5) {
                    Circle().fill(Palette.connected.color).frame(width: 6, height: 6)
                    Text(state.modelTitle).font(.system(size: 11)).foregroundStyle(Palette.secondaryText.color)
                }
                .padding(.bottom, 3)
                HStack(spacing: 7) {
                    Text(pair.label).font(.system(size: 14, weight: .semibold)).foregroundStyle(Palette.white.color)
                    tags(isMuted: isMuted)
                    Spacer()
                    Text(state.masterMuted ? "All muted" : isMuted ? "Muted" : "\(LevelText.fader(db)) dB")
                        .font(.system(size: 13, weight: .medium).monospacedDigit())
                        .foregroundStyle((isMuted ? Palette.muteText : Palette.text).color)
                }
                .frame(height: 18)
                bar(position, isMuted: isMuted)
                    .padding(.top, 4)
                    // A held key repeats every 83 ms.  Longer than that and
                    // even, so the bar glides instead of stopping at each step.
                    .animation(reduceMotion ? nil : .linear(duration: 0.1), value: position)
            }
            .lineLimit(1)
        }
        .padding(.leading, 20).padding(.trailing, 22)
        .frame(width: Self.size.width, height: Self.size.height)
        // Solid, or macOS's bar would show through.
        .background(Palette.list.color, in: shape)
        .overlay { shape.strokeBorder(.white.opacity(0.12)) }
    }

    /// As on the strip, but only those that are on.
    private func tags(isMuted: Bool) -> some View {
        HStack(spacing: 4) {
            if state.isMonitor(pair), state.isMono(pair) {
                TagButton(title: "MONO", help: "", label: pair.label, isOn: true) {}.frame(width: 38)
            }
            if state.isMonitor(pair), state.isMonitorDimmed {
                TagButton(title: "DIM", help: "", label: pair.label, isOn: true) {}.frame(width: 28)
            }
            if !isMuted, let side = state.mutedSide(of: pair) {
                TagButton(title: "M\(side)", help: "", label: pair.label, isOn: true, lit: Palette.mute, litText: Palette.white) {}
                    .frame(width: 26)
            }
        }
        .frame(height: 15)
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 24, style: .continuous) }

    private func bar(_ position: Double, isMuted: Bool) -> some View {
        GeometryReader { space in
            let markWidth = 3.0, x = (space.size.width - markWidth) * position
            ZStack(alignment: .leading) {
                Capsule().fill(Palette.well.color).frame(height: 6)
                Capsule().fill((isMuted ? Palette.silentFaderLine : Palette.faderLine).color)
                    .frame(width: x + markWidth, height: 6)
                RoundedRectangle(cornerRadius: 1.5).fill((isMuted ? Palette.secondaryText : Palette.white).color)
                    .shadow(color: .black.opacity(0.6), radius: 1.5)
                    .frame(width: markWidth).offset(x: x)
            }
        }
        .frame(height: 14)
    }
}

/// The window the bar is in: above everything, never clicked or focused.
@MainActor
final class VolumeBarPanel {
    private unowned let state: MixerState
    private lazy var panel = makePanel()
    private var hiding: Task<Void, Never>?

    init(state: MixerState) { self.state = state }

    /// Until macOS's bar is gone, about 1.6 seconds after the last key.
    func show() {
        hiding?.cancel()
        if !panel.isVisible {
            panel.alphaValue = 0
            place(over: nil)
        }
        panel.orderFrontRegardless()
        // macOS's bar comes about 70 ms after the key: be there before it.
        fade(to: 1, seconds: 0.05)
        hiding = Task {
            let start = ContinuousClock.now
            var macBar: CGRect?
            repeat {
                macBar = Self.macBar()
                if let macBar { place(over: macBar) }
                guard await Self.wait(seconds: 0.03) else { return }
            } while start.duration(to: .now) < .seconds(macBar == nil ? 1.5 : 3)
            fade(to: 0, seconds: 0.28)
            guard await Self.wait(seconds: 0.28) else { return }
            panel.orderOut(nil)
        }
    }

    /// False if another key was pressed meanwhile.
    private static func wait(seconds: Double) async -> Bool {
        (try? await Task.sleep(for: .seconds(seconds))) != nil
    }

    private func fade(to alpha: Double, seconds: Double) {
        NSAnimationContext.runAnimationGroup {
            $0.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : seconds
            panel.animator().alphaValue = alpha
        }
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: CGRect(origin: .zero, size: VolumeBar.size),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = NSWindow.Level(rawValue: Self.macBarLevel + 1)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.canHide = false
        panel.animationBehavior = .none
        panel.contentView = NSHostingView(rootView: Content(state: state))
        return panel
    }

    private struct Content: View {
        let state: MixerState
        var body: some View {
            if let pair = state.volumeKeyPair { VolumeBar(state: state, pair: pair) }
        }
    }

    // MARK: - macOS's bar

    // As on macOS 27.3.  On a version where it's different, both are visible.
    private static let macBarLevel = 2005

    /// Its window, if it's on screen, from the top left of the first screen.
    private static func macBar() -> CGRect? {
        let windows = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[CFString: Any]] ?? []
        return windows.first {
            $0[kCGWindowLayer] as? Int == macBarLevel && $0[kCGWindowOwnerName] as? String == "MenuBarAgent"
        }.flatMap { ($0[kCGWindowBounds] as? NSDictionary).flatMap { CGRect(dictionaryRepresentation: $0) } }
    }

    private func place(over macBar: CGRect?) {
        let screens = NSScreen.screens
        guard let first = screens.first else { return }
        let bar = macBar.map { Self.flipped($0, firstScreen: first.frame) }
        guard let screen = bar.flatMap({ bar in screens.first { $0.frame.contains(CGPoint(x: bar.midX, y: bar.midY)) } })
                ?? NSScreen.main else { return }
        panel.setFrameOrigin(Self.origin(over: bar, screen: screen.frame, visible: screen.visibleFrame))
    }

    /// AppKit counts from the bottom left of the first screen.
    static func flipped(_ rect: CGRect, firstScreen: CGRect) -> CGRect {
        CGRect(x: rect.minX, y: firstScreen.maxY - rect.maxY, width: rect.width, height: rect.height)
    }

    /// macOS's bar starts 11 points below the top of its window, which is at
    /// the menu bar, and is smaller than ours.
    static func origin(over macBar: CGRect?, screen: CGRect, visible: CGRect) -> CGPoint {
        let right = screen.maxX - 2 - VolumeBar.size.width
        return CGPoint(x: min(right, macBar.map { $0.midX - VolumeBar.size.width / 2 } ?? right),
                       y: (macBar?.maxY ?? visible.maxY) - 3 - VolumeBar.size.height)
    }
}
