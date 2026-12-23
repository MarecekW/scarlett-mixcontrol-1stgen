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
    @Environment(\.hasCompactStrips) private var isCompact

    private var left: UInt16 { pair.outputs[0].wValue }
    private var outputs: [UInt16] { pair.outputs.map(\.wValue) }
    private var isMonitor: Bool { left == state.monitorPairLeftWValue }
    private var hasLevel: Bool { state.profile.hasGainStage(wValue: left) }

    var body: some View {
        let choice = state.routeChoice(ofPair: pair)
        let isPanelMuted = isMonitor && state.frontPanelMutes
        let isSilent = state.masterMuted || isPanelMuted || (hasLevel && outputs.allSatisfy(state.outputMuted))
        Strip(name: pair.label, background: isSilent ? Palette.silentStrip : Palette.outputStrip, number: MixerState.number(of: pair)) {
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
                let impliedBy = state.masterMuted ? "Every output is muted"
                    : isPanelMuted ? "Muted with the button on the interface" : nil
                if isCompact {
                    let isMuted = outputs.allSatisfy(state.outputMuted)
                    MuteButton(title: "M", label: pair.label, isOn: isMuted, impliedBy: impliedBy) {
                        outputs.forEach { state.userSetOutputMute(wValue: $0, muted: !isMuted) }
                    }
                    if isMonitor { dimButton }
                } else {
                    ForEach(pair.outputs, id: \.wValue) { output in
                        let isMuted = state.outputMuted(output.wValue), side = output.isLeft ? "L" : "R"
                        MuteButton(title: "M\(side)", label: "\(pair.label) \(side)", isOn: isMuted, impliedBy: impliedBy) {
                            state.userSetOutputMute(wValue: output.wValue, muted: !isMuted)
                        }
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
                Text("Fixed").modifier(ReadoutFace()).help("This output has no level of its own. Set it in the mix it plays.")
            }
            OutputPeak(state: state, pair: pair)
        } plate: {
            NamePlate(name: pair.label, color: Palette.namePlate, isSilent: isSilent)
                .contextMenu { menu(choice) }
        }
    }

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
        if let bus = choice.mix {
            Button("Open \(setup.title(ofMix: bus))") {
                AppController.shared.open(mix: setup.mix(of: bus), of: state)
                if isCompact { AppController.shared.showMainWindow() }
            }
        }
        Divider()
        Button("Hide \(pair.label)") {
            isCompact ? state.userToggleMenuBarOutput(label: pair.label) : state.userToggleOutputPairVisible(label: pair.label)
        }
    }

    private func routes(_ choice: RouteChoice) -> some View {
        RouteItems(setup: setup, profile: state.profile, choice: choice) { state.setRoute($0, ofPair: pair) }
    }

    @ViewBuilder
    private func monoButton(_ choice: RouteChoice) -> some View {
        if case .stereoMix(let mixPair) = choice {
            let isOn = state.monoMixPairs.contains(mixPair)
            let others = state.listeners(toMix: mixPair * 2, except: pair)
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
