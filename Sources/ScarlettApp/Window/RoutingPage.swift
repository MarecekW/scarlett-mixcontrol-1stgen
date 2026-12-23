import SwiftUI
import ScarlettCore

/// What each output plays, and what the Mac records on each USB input.
@MainActor
struct RoutingPage: View {
    let state: MixerState
    let setup: MixerSetup

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                outputs
                usbInputs
            }
            .padding(12)
        }
        .font(.system(size: 11))
    }

    private var outputs: some View {
        VStack(spacing: 7) {
            heading("Outputs", "What each output plays") {
                quickButton("Each mix to its own output", .eachMix,
                            "Monitor plays the first mix, the next pair the second. Outputs without a mix are turned off.")
                quickButton("Main mix everywhere", .mainMix, "Every output plays \(setup.title(ofMix: 0))")
                quickButton("DAW direct", .playback, "Outputs 1+2 play DAW 1+2, 3+4 play DAW 3+4, at full level past the mix faders")
            }
            // Two columns in the default window, one in a small one.
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 480), spacing: 1)], spacing: 1) {
                ForEach(state.physicalOutputGroups, id: \.label) { OutputRow(state: state, setup: setup, pair: $0) }
            }
        }
    }

    private var usbInputs: some View {
        let inputs = 0..<state.visibleUSBInputCount
        let changed = inputs.filter(state.isUSBInputChanged).count
        return VStack(spacing: 7) {
            heading("USB inputs", "What your DAW records on each input") {
                if changed > 0 { Text("\(changed) changed").foregroundStyle(Palette.solo.color) }
                if changed > 0 || inputs.contains(where: { state.usbInputs[$0] == nil }) {
                    Button("Reset") { state.resetUSBInputs() }.buttonStyle(BarButtonStyle())
                        .help("Back to what the interface has at first")
                }
            }
            .frame(minHeight: 23)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 210), spacing: 1)], spacing: 1) {
                ForEach(inputs, id: \.self, content: usbInput)
            }
        }
    }

    private func usbInput(_ input: Int) -> some View {
        let source = state.usbInputs[input], color = setup.color(ofSource: source)
        return HStack(spacing: 7) {
            Text("\(input + 1)").fontWeight(.semibold).foregroundStyle(.white)
                .frame(width: 28).frame(maxHeight: .infinity)
                .background(Palette.plate(color).color)
            SourceMenu(title: setup.titleWithName(of: source), label: "Source of USB input \(input + 1)",
                       fill: Palette.routeField(color), showsArrow: true) {
                SingleSourceItems(setup: setup, profile: state.profile, current: source) {
                    state.userSetCaptureRoute(channel: input, to: $0)
                }
            }
            .frame(height: 21)
            .overlay {
                if state.isUSBInputChanged(input) { RoundedRectangle(cornerRadius: 2).strokeBorder(Palette.solo.color) }
            }
            SourceListMeter(state: state, sources: [source ?? .off]).frame(width: 26)
        }
        .padding(.trailing, 7)
        .frame(height: 28)
        .background(Palette.strip.color)
    }

    // MARK: - Headings

    private func heading(_ title: String, _ detail: String, @ViewBuilder buttons: () -> some View) -> some View {
        HStack(spacing: 6) {
            Text(title).font(.system(size: 13, weight: .semibold))
            Text(detail).foregroundStyle(Palette.secondaryText.color)
            Spacer()
            buttons()
        }
        .lineLimit(1)
    }

    private func quickButton(_ title: String, _ routing: QuickRouting, _ help: String) -> some View {
        Button(title) { state.edit { $0.route(routing, profile: state.profile) } }
            .buttonStyle(BarButtonStyle())
            .help(help)
    }
}

@MainActor
private struct OutputRow: View {
    let state: MixerState
    let setup: MixerSetup
    let pair: MixerState.OutputPair
    /// Two menus, though both sides still belong together.
    @State private var showsSides = false

    var body: some View {
        let choice = state.routeChoice(ofPair: pair), isSplit = showsSides || choice.isSplit
        HStack(spacing: 8) {
            plate(choice)
            if isSplit {
                sideMenu("L", choice.sides.left) { state.setRoute(setup.routeChoice(left: $0, right: choice.sides.right), ofPair: pair) }
                sideMenu("R", choice.sides.right) { state.setRoute(setup.routeChoice(left: choice.sides.left, right: $0), ofPair: pair) }
            } else {
                SourceMenu(title: setup.title(of: choice), label: "Source for \(pair.label)",
                           fill: Palette.routeField(setup.color(of: choice)), showsArrow: true) {
                    RouteItems(setup: setup, profile: state.profile, choice: choice) { state.setRoute($0, ofPair: pair) }
                }
                .frame(height: 21)
            }
            Button("Split L/R") {
                if choice.isSplit { state.setRoute(setup.joined(choice), ofPair: pair) }
                showsSides = !isSplit
            }
            .buttonStyle(BarButtonStyle(kind: isSplit ? .lit : .normal))
            .help(isSplit ? "One source for both sides" : "A source for each side")
            .accessibilityAddTraits(isSplit ? .isSelected : [])
            OutputListMeters(state: state, pair: pair).frame(width: 60)
        }
        .padding(.trailing, 8)
        .frame(height: 30)
        .background(Palette.strip.color)
    }

    /// Opens the mix it plays, if it does.
    @ViewBuilder
    private func plate(_ choice: RouteChoice) -> some View {
        let plate = HStack {
            Text(pair.label).fontWeight(.semibold)
            Spacer(minLength: 0)
            Text(MixerState.number(of: pair)).font(.system(size: 10)).opacity(0.85)
        }
        .foregroundStyle(.white).lineLimit(1)
        .padding(.horizontal, 10)
        .frame(width: 150).frame(maxHeight: .infinity)
        .background(Palette.plate(setup.color(of: choice)).color)

        if let bus = choice.mix {
            Button { AppController.shared.open(mix: setup.mix(of: bus), of: state) } label: { plate.contentShape(Rectangle()) }
                .buttonStyle(.plain)
                .help("Open \(setup.title(ofMix: bus)) in the mixer")
        } else {
            plate
        }
    }

    private func sideMenu(_ side: String, _ source: MixBus?, choose: @escaping (MixBus) -> Void) -> some View {
        HStack(spacing: 6) {
            Text(side).foregroundStyle(Palette.secondaryText.color)
            SourceMenu(title: setup.titleWithName(of: source), label: "Source for \(pair.label) \(side)",
                       fill: Palette.routeField(setup.color(ofSource: source)), showsArrow: true) {
                SingleSourceItems(setup: setup, profile: state.profile, current: source, choose: choose)
            }
            .frame(height: 21)
        }
    }
}

private extension RouteChoice {
    /// Two sources that don't belong together.
    var isSplit: Bool {
        if case .split(let left, let right) = self { return left != nil || right != nil }
        return false
    }
}
