import AppKit
import SwiftUI
import XCTest
import ScarlettCore
import ScarlettTestSupport
@testable import ScarlettApp

/// Renders the mixer with sample levels, to look at it without the app or an
/// interface:  RENDER_PREVIEWS=/tmp/previews swift test --filter DesignPreview
@MainActor
final class DesignPreview: XCTestCase {
    func testRender() throws {
        guard let path = ProcessInfo.processInfo.environment["RENDER_PREVIEWS"] else {
            throw XCTSkip("Set RENDER_PREVIEWS to a folder")
        }
        let folder = URL(fileURLWithPath: path)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let rig = sampleRig()
        let setup = try XCTUnwrap(rig.state.setup)
        let strips = HStack(spacing: 1) {
            ForEach(setup.strips, id: \.self) {
                ChannelStripView(state: rig.state, setup: setup, channel: $0, mix: 0, visible: setup.strips)
            }
        }
        .background(Palette.line.color)
        for input in 0..<18 { rig.state.applyUSBInputs([input: DeviceProfile.scarlett18i8.defaultCaptureSources[input]]) }
        rig.state.applyUSBInputs([8: .m1, 9: .m2])
        rig.state.visibleUSBInputCount = 18
        let outputs = HStack(spacing: 1) {
            ForEach(rig.state.physicalOutputGroups, id: \.label) {
                OutputStripView(state: rig.state, setup: setup, pair: $0)
            }
        }
        .background(Palette.line.color)
        try render(outputs, size: CGSize(width: 4 * 73, height: 505), to: folder.appendingPathComponent("outputs.png"))
        rig.state.selection = [4]
        rig.state.pinnedChannels = [16]
        for page in Page.allCases {
            AppController.shared.page = page
            try render(MainWindow(state: rig.state), size: CGSize(width: 1180, height: 540),
                       to: folder.appendingPathComponent("window-\(page).png"))
        }
        AppController.shared.page = .device
        try render(MainWindow(state: rig.state), size: CGSize(width: 900, height: 420), to: folder.appendingPathComponent("window-device-small.png"))
        rig.state.pinnedChannels = [0, 1, 16]
        rig.state.selection = []
        try render(MenuBarPanel(state: rig.state), size: CGSize(width: 480, height: 350), to: folder.appendingPathComponent("panel.png"))
        rig.state.pinnedChannels = []
        try render(MenuBarPanel(state: rig.state), size: CGSize(width: 400, height: 350), to: folder.appendingPathComponent("panel-empty.png"))
        rig.state.pinnedChannels = [16]
        for section in SettingsSection.allCases {
            AppController.shared.settingsSection = section
            try render(SettingsView(state: rig.state), size: CGSize(width: 600, height: 400),
                       to: folder.appendingPathComponent("settings-\(section).png"))
        }
        AppController.shared.settingsSection = .general
        let level = rig.state.pairAtten(leftWValue: 0)
        for (name, change) in [("badges", { rig.state.userSetOutputMute(wValue: 0, muted: true); rig.state.setMono(true, mixPair: 0) }),
                               ("dim", { rig.state.userSetOutputMute(wValue: 0, muted: false); rig.state.setMono(false, mixPair: 0) }),
                               ("on", rig.state.userToggleDim),
                               ("muted", { rig.state.press(.init(key: .mute)) }), ("all-muted", { rig.state.userSetMasterMute(true) }),
                               ("off", { rig.state.userSetMasterMute(false); rig.state.press(.init(key: .mute))
                                         rig.state.userSetPairAtten(leftWValue: 0, db: MixGain.floorDb) })] as [(String, () -> Void)] {
            change()
            try render(VolumeBar(state: rig.state, pair: try XCTUnwrap(rig.state.volumeKeyPair)), size: VolumeBar.size, isPlain: true,
                       to: folder.appendingPathComponent("volume-\(name).png"))
        }
        rig.state.userToggleDim()
        rig.state.userSetPairAtten(leftWValue: 0, db: level)
        AppController.shared.page = .mixer
        rig.state.edit { $0.splitMix(pair: 1); $0[2, 2].isSoloed = true }
        rig.state.setMono(true, mixPair: 0)
        rig.state.selectedMix = 2
        rig.state.setShown(false, channels: [2])
        try render(MainWindow(state: rig.state), size: CGSize(width: 900, height: 420),
                   to: folder.appendingPathComponent("window-small.png"))
        rig.state.undo()
        rig.state.selectedMix = 0
        rig.state.setMono(false, mixPair: 0)
        let big = TestRig(.scarlett18i20, reads: .real)
        big.usb.preset(MixerSetup.standard(for: .scarlett18i20).image(for: .scarlett18i20))
        big.connect()
        big.state.visiblePairLabels = Set(big.state.physicalOutputGroups.map(\.label))
        big.state.applyFrontPanel(.init(potAttenuationDb: -12, dim: false, mute: true))
        try render(MainWindow(state: big.state), size: CGSize(width: 1180, height: 540),
                   to: folder.appendingPathComponent("window-18i20.png"))
        let new = TestRig(.scarlett18i8, reads: .zeroLevelsAndRouting)
        new.connect()
        try render(MainWindow(state: new.state), size: CGSize(width: 900, height: 420),
                   to: folder.appendingPathComponent("window-first.png"))
        new.state.disconnect(.waiting)
        try render(MainWindow(state: new.state), size: CGSize(width: 900, height: 420), isPlain: true,
                   to: folder.appendingPathComponent("window-waiting.png"))
        rig.state.presets = [ScarlettPreset(name: "Podcast", setup: setup),
                             ScarlettPreset(name: "Studio", setup: .standard(for: .scarlett8i6))]
        try render(PresetsMenu(state: rig.state) {}.background(Palette.strip.color), size: CGSize(width: 270, height: 260),
                   to: folder.appendingPathComponent("presets.png"))
        try render(ChannelEditor(state: rig.state, setup: setup, channel: 4, wantsName: .constant(false)).background(Palette.window.color),
                   size: CGSize(width: 208, height: 180), to: folder.appendingPathComponent("editor.png"))
        rig.state.selection = [1]
        try render(strips, size: CGSize(width: CGFloat(setup.strips.count) * 73, height: 505),
                   to: folder.appendingPathComponent("channels.png"))
    }

    private func sampleRig() -> TestRig {
        let rig = TestRig(.scarlett18i8, reads: .zeroLevelsAndRouting)
        rig.connect()
        rig.state.userLoadStandardSetup()
        rig.state.edit { setup in
            for (channel, name, color) in [(0, "Vocal", 1), (1, "Guitar", 2), (4, "SY77", 5), (16, "Mac audio", 7)] {
                setup.channels[channel].name = name
                setup.channels[channel].color = color
            }
            setup.link(channel: 4)
            setup[4, 0].level = -4
            setup[1, 0].pan = -0.4
            setup[2, 0].isMuted = true
            setup[6, 0].level = MixGain.floorDb
        }
        rig.state.userSetPad(channel: 1, on: true)
        rig.state.edit {
            $0.mixes[0] = .init(name: "Main", color: 7)
            $0.mixes[2] = .init(name: "Phones", color: 4)
            ($0.outputs[2], $0.outputs[3]) = (.m3, .m4)
            ($0.outputs[4], $0.outputs[5]) = (.analog1, .m1)
        }
        rig.state.userSetPairAtten(leftWValue: 0, db: -12)
        rig.state.userToggleDim()
        rig.state.userSetOutputMute(wValue: 3, muted: true)
        var peaks = PeakReading.empty
        for (input, level) in ([-19, -24, -.infinity, -.infinity, -13, -15] as [Double]).enumerated() { peaks.inputs[input] = level }
        (peaks.daw[0], peaks.daw[1]) = (-9, -2)
        for bus in 0..<4 { peaks.mixer[bus] = [-8, -6, -10, -9][bus] }
        let now = peaks
        peaks.inputs[0] = -6.2
        peaks.daw[1] = 0
        rig.state.show(peaks)
        rig.state.show(now)
        return rig
    }

    /// In a real, never shown window, so that menus and scroll views are
    /// drawn as in the app.
    private func render(_ view: some View, size: CGSize, isPlain: Bool = false, to url: URL) throws {
        _ = NSApplication.shared
        let host = NSHostingView(rootView: view.environment(\.colorScheme, .dark))
        host.frame = CGRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: .darkAqua)
        window.contentView = host
        for _ in 0..<5 {
            RunLoop.current.run(until: Date() + 0.05)
            host.layoutSubtreeIfNeeded()
        }
        if isPlain {
            // Nothing from AppKit in it, which `cacheDisplay` leaves blank.
            let renderer = ImageRenderer(content: view.frame(width: size.width, height: size.height))
            renderer.scale = 2
            let image = NSBitmapImageRep(cgImage: try XCTUnwrap(renderer.cgImage))
            return try XCTUnwrap(image.representation(using: .png, properties: [:])).write(to: url)
        }
        let image = try XCTUnwrap(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(size.width) * 2, pixelsHigh: Int(size.height) * 2, bitsPerSample: 8,
            samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        image.size = size
        host.cacheDisplay(in: host.bounds, to: image)
        try XCTUnwrap(image.representation(using: .png, properties: [:])).write(to: url)
    }
}
