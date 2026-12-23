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
        let outputs = HStack(spacing: 1) {
            ForEach(rig.state.physicalOutputGroups, id: \.label) {
                OutputStripView(state: rig.state, setup: setup, pair: $0)
            }
        }
        .background(Palette.line.color)
        try render(outputs, size: CGSize(width: 4 * 73, height: 505), to: folder.appendingPathComponent("outputs.png"))
        rig.state.selection = [4]
        try render(ChannelEditor(state: rig.state, setup: setup, channel: 4, mix: 0).background(Palette.window.color),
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
        rig.state.peaks = peaks
        peaks.inputs[0] = -6.2
        peaks.daw[1] = 0
        rig.state.peaksMax = peaks
        return rig
    }

    /// In a real, never shown window, so that menus and scroll views are
    /// drawn as in the app.
    private func render(_ view: some View, size: CGSize, to url: URL) throws {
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
        let image = try XCTUnwrap(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(size.width) * 2, pixelsHigh: Int(size.height) * 2, bitsPerSample: 8,
            samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        image.size = size
        host.cacheDisplay(in: host.bounds, to: image)
        try XCTUnwrap(image.representation(using: .png, properties: [:])).write(to: url)
    }
}
