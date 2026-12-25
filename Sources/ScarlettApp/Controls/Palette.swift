import SwiftUI
import ScarlettCore

/// An sRGB colour that can be mixed, as `Color` can't on macOS 14.
struct RGB: Equatable {
    var red, green, blue: Double

    /// 0xe5484d
    init(_ hex: UInt32) {
        red = Double(hex >> 16 & 0xff) / 255
        green = Double(hex >> 8 & 0xff) / 255
        blue = Double(hex & 0xff) / 255
    }

    init(grey: Double) { (red, green, blue) = (grey / 255, grey / 255, grey / 255) }

    var color: Color { Color(.sRGB, red: red, green: green, blue: blue) }

    /// This colour laid over another one.
    func over(_ base: RGB, _ amount: Double) -> RGB {
        var result = base
        result.red += (red - base.red) * amount
        result.green += (green - base.green) * amount
        result.blue += (blue - base.blue) * amount
        return result
    }
}

/// The mixer's colours.
enum Palette {
    static let window = RGB(grey: 25)
    static let strip = RGB(grey: 47)
    static let outputStrip = RGB(grey: 39)
    static let silentStrip = RGB(grey: 35)
    static let line = RGB(grey: 14)
    static let well = RGB(grey: 9)
    static let namePlate = RGB(grey: 64)

    static let bar = RGB(grey: 38)
    static let button = RGB(grey: 58)
    static let list = RGB(grey: 33)
    static let groupHeading = RGB(grey: 42)
    static let selectedRow = RGB(grey: 65)
    static let tabRow = RGB(grey: 30)
    static let tab = RGB(grey: 45)

    /// The logo's red.
    static let logo = RGB(0xe62e24)
    static let connected = RGB(0x4fbf6d)
    static let inactive = RGB(0x7f848a)
    static let pin = RGB(0x7db0ff)
    static let dangerButton = RGB(0x2a1d1e)
    static let dangerText = RGB(0xffb3ad)

    static let text = RGB(0xe4e6e8)
    static let secondaryText = RGB(0xa3a8ae)
    static let scaleText = RGB(0xaeb3b8)
    static let buttonText = RGB(0xd0d4d8)
    static let white = RGB(0xffffff)
    static let mute = RGB(0xe0383c)
    static let solo = RGB(0xffc53d)
    static let lit = RGB(0xdfe1e4)
    static let tag = RGB(0xe0b04a)
    static let onLight = RGB(0x1d1500)
    static let muteText = RGB(0xff6a66)
    static let impliedMute = RGB(0xff9c96)
    static let faderLine = RGB(0xc4c8cc)
    static let silentFaderLine = RGB(grey: 117)
    static let tick = RGB(0x7d8288)
    /// Behind menus and numbers on a strip of any colour.
    static let field = Color.black.opacity(0.38)

    static let meterLow = RGB(0x2fcf7c)
    static let meterMid = RGB(0xffc83d)
    static let meterHigh = RGB(0xff5147)

    /// What a channel or mix can be coloured, stored as an index.
    static let choices: [RGB] = [
        RGB(grey: 126), RGB(0xe5484d), RGB(0xee7a2b), RGB(0xc99512), RGB(0x3fae4e), RGB(0x12a67c),
        RGB(0x1297b8), RGB(0x3b7bff), RGB(0x6e5bff), RGB(0xa24bf0), RGB(0xe0438f), RGB(0xb8734a),
    ]

    // MARK: - Tinting

    /// Under strong tints, so white text stays readable.
    static let shade = RGB(0x080b14)

    static func strip(_ tint: RGB?, isSilent: Bool) -> RGB {
        isSilent ? (tint ?? silentStrip).over(silentStrip, 0.05) : (tint ?? strip).over(strip, 0.36)
    }

    static func plate(_ tint: RGB?) -> RGB { tint?.over(shade, 0.76) ?? namePlate }

    static func routeField(_ tint: RGB?) -> Color { tint?.over(RGB(grey: 17), 0.62).color ?? field }

    /// nil for no colour, and for an index from a later version.
    static func choice(_ index: Int?) -> RGB? {
        index.flatMap { $0 > 0 && choices.indices.contains($0) ? choices[$0] : nil }
    }
}

extension MixerSetup {
    /// As chosen, or else one for each pair, so mixes can be told apart.
    func colorIndex(ofMix bus: Int) -> Int {
        let chosen = mixes[mix(of: bus)].color
        return chosen.flatMap { Palette.choices.indices.contains($0) ? $0 : nil } ?? [7, 4, 9, 11][bus / 2 % 4]
    }

    func color(ofMix bus: Int) -> RGB { Palette.choices[colorIndex(ofMix: bus)] }

    /// The colour of the mix; nil for anything else.
    func color(of choice: RouteChoice) -> RGB? {
        switch choice {
        case .stereoMix(let pair): return color(ofMix: pair * 2)
        case .monoMix(let bus):    return color(ofMix: bus)
        default:                   return nil
        }
    }
}
