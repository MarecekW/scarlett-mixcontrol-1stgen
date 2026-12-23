import SwiftUI
import ScarlettCore

/// Space a column keeps above and below its scale, for half a fader cap.
private enum FaderInset {
    static let top: CGFloat = 18
    static let bottom: CGFloat = 19
}

private extension LevelScale {
    func y(_ db: Double, height: CGFloat) -> CGFloat {
        FaderInset.top + (height - FaderInset.top - FaderInset.bottom) * (1 - position(of: db))
    }
}

struct Fader: View {
    @Binding var db: Double
    let scale: LevelScale
    let label: String
    /// Drawn darker while nothing gets through.
    var isSilent = false
    let reset: () -> Void
    let editing: (Bool) -> Void

    private static let capSize = CGSize(width: 18, height: 32)

    var body: some View {
        GeometryReader { geometry in
            let height = geometry.size.height, y = scale.y(db, height: height)
            let travel = height - FaderInset.top - FaderInset.bottom
            ZStack(alignment: .top) {
                Rectangle().fill(Palette.scaleText.color).frame(height: 1)
                    .offset(y: scale.y(0, height: height))
                // The slot the cap's middle runs in: as tall as the meter.
                Capsule().fill(Palette.well.color).frame(width: 3, height: travel).offset(y: FaderInset.top)
                Capsule().fill((isSilent ? Palette.silentFaderLine : Palette.faderLine).color)
                    .frame(width: 3, height: max(0, FaderInset.top + travel - y)).offset(y: y)
                cap.offset(y: y - Self.capSize.height / 2)
            }
            // All of it can be grabbed; offsets don't count for the size.
            .frame(width: geometry.size.width, height: height, alignment: .top)
            .modifier(Adjustable(db: $db, scale: scale, axis: .vertical, length: travel, label: label,
                                 reset: reset, editing: editing))
        }
        .frame(width: 24)
    }

    private var cap: some View {
        RoundedRectangle(cornerRadius: 2)
            .fill(LinearGradient(stops: [
                .init(color: RGB(0x7f858b).color, location: 0), .init(color: RGB(0xc3c8cd).color, location: 0.12),
                .init(color: RGB(0xa4a9af).color, location: 0.44), .init(color: RGB(grey: 95).color, location: 0.47),
                .init(color: RGB(grey: 95).color, location: 0.53), .init(color: RGB(0xb3b8bd).color, location: 0.56),
                .init(color: RGB(0x8b9096).color, location: 0.88), .init(color: RGB(grey: 101).color, location: 1),
            ], startPoint: .top, endPoint: .bottom))
            .overlay(Rectangle().fill(.white).frame(height: 2))
            .brightness(isSilent ? -0.25 : 0)
            .frame(width: Self.capSize.width, height: Self.capSize.height)
            .shadow(color: .black.opacity(0.67), radius: 2, y: 2)
    }
}

/// A fader lying down, as a bar with its level on it.
struct LevelBar: View {
    @Binding var db: Double
    let scale: LevelScale
    let color: RGB
    let label: String
    var isSilent = false
    let reset: () -> Void
    let editing: (Bool) -> Void

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            ZStack(alignment: .leading) {
                Palette.well.color
                color.over(RGB(grey: 34), 0.6).color
                    .overlay(alignment: .trailing) { Palette.lit.color.frame(width: 2) }
                    .frame(width: max(2, width * scale.position(of: db)))
                    .opacity(isSilent ? 0.3 : 1)
                Text(LevelText.fader(db)).font(.system(size: 10.5).monospacedDigit())
                    .foregroundStyle((isSilent ? Palette.secondaryText : Palette.text).color)
                    .shadow(color: .black.opacity(0.6), radius: 1).padding(.leading, 6)
            }
            .modifier(Adjustable(db: $db, scale: scale, axis: .horizontal, length: width, label: label,
                                 reset: reset, editing: editing))
        }
    }
}

private extension Adjustable {
    /// For a level on a scale.
    init(db: Binding<Double>, scale: LevelScale, axis: Axis, length: CGFloat, label: String,
         reset: @escaping () -> Void, editing: @escaping (Bool) -> Void) {
        self.init(position: Binding { scale.position(of: db.wrappedValue) } set: { db.wrappedValue = scale.db(at: $0) },
                  axis: axis, length: length, label: label, valueText: LevelText.fader(db.wrappedValue) + " dB",
                  step: { direction, isFine in db.wrappedValue = scale.stepped(db.wrappedValue, direction, isFine: isFine) },
                  reset: reset, editing: editing)
    }
}

/// The numbers beside a fader.
struct FaderScale: View {
    let scale: LevelScale

    var body: some View {
        Canvas { context, size in
            for db in scale.marks {
                let y = scale.y(db, height: size.height)
                let text = Text("\(Int(abs(db)))").font(.system(size: 9, weight: db == 0 ? .semibold : .regular).monospacedDigit())
                    .foregroundStyle(db == 0 ? .white : Palette.scaleText.color)
                context.draw(text, at: CGPoint(x: size.width / 2, y: y))
                context.fill(Path(CGRect(x: size.width - 3, y: y - 0.5, width: 3, height: 1)), with: .color(Palette.tick.color))
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// One bar of a meter beside a fader.
struct LevelMeter: View {
    let db: Double
    let peak: Double
    let scale: LevelScale

    var body: some View {
        Canvas { context, size in
            let top = scale.y(scale.maxDb, height: size.height), bottom = size.height - FaderInset.bottom
            let bar = CGRect(x: 0, y: top, width: size.width, height: bottom - top)
            context.fill(Path(bar), with: .color(Palette.well.color))
            LevelMeter.fill(&context, db: db, from: CGPoint(x: 0, y: bottom), to: CGPoint(x: 0, y: top), in: bar, scale: scale)
            if peak > LevelScale.lowest {
                let y = max(top, scale.y(peak, height: size.height) - 0.5)
                context.fill(Path(CGRect(x: 0, y: y, width: size.width, height: 1)), with: .color(Palette.lit.color))
            }
        }
        .accessibilityHidden(true)
    }

    /// Green to amber at −12 dB, red from −3.
    static func fill(_ context: inout GraphicsContext, db: Double, from start: CGPoint, to end: CGPoint,
                     in bar: CGRect, scale: LevelScale) {
        // Below the scale is only an input's own noise, about −96 dB.
        guard db > LevelScale.lowest else { return }
        let level = scale.position(of: db)
        let isVertical = start.x == end.x
        let filled = isVertical
            ? CGRect(x: bar.minX, y: bar.maxY - bar.height * level, width: bar.width, height: bar.height * level)
            : CGRect(x: bar.minX, y: bar.minY, width: bar.width * level, height: bar.height)
        let amber = scale.position(of: -12), red = scale.position(of: -3)
        let gradient = Gradient(stops: [
            .init(color: Palette.meterLow.color, location: 0), .init(color: Palette.meterLow.color, location: amber),
            .init(color: Palette.meterMid.color, location: amber), .init(color: Palette.meterMid.color, location: red),
            .init(color: Palette.meterHigh.color, location: red), .init(color: Palette.meterHigh.color, location: 1),
        ])
        context.fill(Path(filled), with: .linearGradient(gradient, startPoint: start, endPoint: end))
    }
}

/// The small meter in lists.
struct ListMeter: View {
    let db: Double

    var body: some View {
        Canvas { context, size in
            let bar = CGRect(origin: .zero, size: size)
            context.fill(Path(bar), with: .color(Palette.well.color))
            LevelMeter.fill(&context, db: db, from: .zero, to: CGPoint(x: size.width, y: 0), in: bar, scale: .output)
        }
        .frame(height: 4)
        .accessibilityHidden(true)
    }
}
