import SwiftUI
import ScarlettCore

/// A pair of outputs: what it plays, its level, mutes, and for Monitor also
/// mono and Dim.
@MainActor
struct OutputStripView: View {
    let state: MixerState
    let setup: MixerSetup
    let pair: MixerState.OutputPair
    @State private var isTyping = false

    private var left: UInt16 { pair.outputs[0].wValue }
    private var outputs: [UInt16] { pair.outputs.map(\.wValue) }
    private var isMonitor: Bool { left == state.monitorPairLeftWValue }
    private var hasLevel: Bool { state.profile.hasGainStage(wValue: left) }

    var body: some View {
        let choice = state.routeChoice(ofPair: pair)
        let isPanelMuted = isMonitor && state.frontPanelMutes
        let isSilent = state.masterMuted || isPanelMuted || (hasLevel && outputs.allSatisfy(state.outputMuted))
        Strip(name: pair.label, background: isSilent ? Palette.silentStrip : Palette.outputStrip, number: number) {
            SourceMenu(title: setup.title(of: choice), label: "Source for \(pair.label)",
                       fill: Palette.routeField(setup.color(of: choice))) { routes(choice) }
        } tags: {
            if isMonitor { monoButton(choice); dimButton }
        } pan: {
            if isMonitor, state.frontPanelControlsMonitor, let knob = state.hwMonitor?.potAttenuationDb {
                Text("Knob \(LevelText.fader(knob))").font(.system(size: 9.5)).foregroundStyle(Palette.scaleText.color)
                    .help("The volume knob on the interface")
            }
        } buttons: {
            if hasLevel {
                ForEach(pair.outputs, id: \.wValue) { output in
                    let isMuted = state.outputMuted(output.wValue), side = output.isLeft ? "L" : "R"
                    MuteButton(title: "M\(side)", label: "\(pair.label) \(side)", isOn: isMuted,
                               impliedBy: state.masterMuted ? "Every output is muted"
                                   : isPanelMuted ? "Muted with the button on the interface" : nil) {
                        state.userSetOutputMute(wValue: output.wValue, muted: !isMuted)
                    }
                }
            }
        } level: {
            if hasLevel {
                Fader(db: level, scale: .output, label: pair.label, isSilent: isSilent,
                      reset: { level.wrappedValue = 0 }, editing: state.setEditing)
                    .contextMenu { menu(choice) }
            } else {
                Color.clear.frame(width: 24)
            }
            FaderScale(scale: .output)
            OutputMeters(state: state, pair: pair)
        } readout: {
            if hasLevel {
                LevelField(db: level.wrappedValue, isTyping: $isTyping, scale: .output, label: pair.label) {
                    level.wrappedValue = $0
                }
            } else {
                Text("Fixed").modifier(ReadoutFace()).help("This output has no level control")
            }
            OutputPeak(state: state, pair: pair)
        } plate: {
            NamePlate(name: pair.label, color: Palette.namePlate, isSilent: isSilent)
                .contextMenu { menu(choice) }
        }
    }

    /// Outputs as macOS and the back panel count them.
    private var number: String { "Out " + outputs.map { "\($0 + 1)" }.joined(separator: "+") }

    private var level: Binding<Double> {
        Binding { state.pairAtten(leftWValue: left) } set: { state.userSetPairAtten(leftWValue: left, db: $0) }
    }

    @ViewBuilder
    private func menu(_ choice: RouteChoice) -> some View {
        if hasLevel {
            Button("Reset to 0 dB") { level.wrappedValue = 0 }
            Button("Set Level…") { isTyping = true }
        }
        Menu("Source") { routes(choice) }
        Divider()
        Button("Hide \(pair.label)") { state.userToggleOutputPairVisible(label: pair.label) }
    }

    private func routes(_ choice: RouteChoice) -> some View {
        RouteItems(setup: setup, profile: state.profile, choice: choice) { state.setRoute($0, ofPair: pair) }
    }

    @ViewBuilder
    private func monoButton(_ choice: RouteChoice) -> some View {
        if case .stereoMix(let mixPair) = choice {
            let isOn = state.monoMixPairs.contains(mixPair)
            let others = state.listeners(toMixPair: mixPair, except: pair)
            let also = others.isEmpty ? "" : " Also affects \(others.formatted(.list(type: .and)))."
            TagButton(title: "MONO", help: "Play \(setup.title(ofMix: mixPair * 2)) in mono.\(also)", label: pair.label,
                      isOn: isOn) { state.setMono(!isOn, mixPair: mixPair) }
        } else {
            TagButton(title: "MONO", help: "", label: pair.label, isOn: false,
                      unavailable: "Only for an output that plays a stereo mix") {}
        }
    }

    private var dimButton: some View {
        TagButton(title: "DIM", help: "Lower by \(Int(MixerState.dimDb)) dB", label: pair.label,
                  isOn: state.dimEnabled || state.frontPanelDims,
                  unavailable: state.frontPanelDims ? "Dimmed with the button on the interface" : nil) {
            state.userToggleDim()
        }
    }
}

/// Menu items that choose what a pair plays, as one stereo source or each side
/// on its own.
struct RouteItems: View {
    let setup: MixerSetup
    let profile: DeviceProfile
    let choice: RouteChoice
    let choose: (RouteChoice) -> Void

    var body: some View {
        let sources = profile.routerPickerSources.map { profile.mixBus(fromWireByte: $0.byte) }.filter { $0 != .off }
        let pairs = SignalSource.stereoPairs(in: sources.compactMap { SignalSource(rawValue: $0.rawValue) })
        Picker("Source", selection: Binding(get: { choice }, set: choose)) {
            Text("Off").tag(RouteChoice.off)
            Section("Mixes") {
                ForEach(setup.mixChoices, id: \.self) { Text(setup.title(of: $0)).tag($0) }
            }
            Section("Playback") {
                ForEach(pairs.filter(\.left.isPlayback)) { Text($0.name).tag(RouteChoice.sources($0)) }
            }
            Section("Inputs") {
                ForEach(pairs.filter { !$0.left.isPlayback }) { Text($0.name).tag(RouteChoice.sources($0)) }
            }
        }
        .pickerStyle(.inline).labelsHidden()
        Divider()
        side("Left", choice.sides.left, sources) { choose(setup.routeChoice(left: $0, right: choice.sides.right)) }
        side("Right", choice.sides.right, sources) { choose(setup.routeChoice(left: choice.sides.left, right: $0)) }
    }

    private func side(_ title: String, _ current: MixBus?, _ sources: [MixBus],
                      _ set: @escaping (MixBus?) -> Void) -> some View {
        Picker(title, selection: Binding(get: { current }, set: set)) {
            Text("Off").tag(MixBus?.some(.off))
            ForEach(sources) { Text(setup.title(ofSide: $0)).tag(MixBus?.some($0)) }
        }
        .pickerStyle(.menu)
    }
}

@MainActor
private struct OutputMeters: View {
    let state: MixerState
    let pair: MixerState.OutputPair

    var body: some View {
        HStack(spacing: 1) {
            ForEach(pair.outputs, id: \.wValue) { output in
                LevelMeter(db: state.outputLevel(output.wValue, in: state.peaks),
                           peak: state.outputLevel(output.wValue, in: state.peaksMax), scale: .output)
                    .frame(width: 6)
            }
        }
        .help("Level after the fader")
    }
}

@MainActor
private struct OutputPeak: View {
    let state: MixerState
    let pair: MixerState.OutputPair

    var body: some View {
        let peaks = pair.outputs.map { state.outputLevel($0.wValue, in: state.peaksMax) }
        let isClipped = pair.outputs.contains { state.sourceLevel(ofOutput: $0.wValue, in: state.peaksMax) >= LevelText.clip }
        PeakField(peak: peaks.max() ?? -.infinity, isClipped: isClipped) {
            pair.outputs.forEach { state.clearMaxPeak(state.setup?.outputs[$0.wValue] ?? .off) }
        }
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
