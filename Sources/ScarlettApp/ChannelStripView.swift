import SwiftUI
import ScarlettCore

/// A channel, or a linked pair of them, in one mix.
@MainActor
struct ChannelStripView: View {
    let state: MixerState
    let setup: MixerSetup
    let channel: Int
    let mix: Int
    var isSelected = false

    private var send: MixerSetup.Send { setup[channel, mix] }
    private var name: String { setup.title(ofChannel: channel) }

    var body: some View {
        let color = Palette.choice(setup.channels[channel].color)
        let isSilent = !setup.isAudible(channel: channel, bus: mix)
        let isLinked = setup.isLinked(channel)
        Strip(background: isSilent ? (color ?? Palette.silentStrip).over(Palette.silentStrip, 0.05)
                                   : (color ?? Palette.strip).over(Palette.strip, 0.36),
              namePlate: color?.over(RGB(0x080b14), 0.76) ?? Palette.namePlate,
              name: name,
              number: isLinked ? "\(channel + 1)+\(channel + 2)" : "\(channel + 1)",
              isSelected: isSelected, isSilent: isSilent) {
            ChannelSourceMenu(state: state, setup: setup, channel: channel)
        } tags: {
            InputSwitches(state: state, inputs: setup.sources(ofStrip: channel).compactMap(\.analogInput))
        } pan: {
            if setup.isStereoMix(mix) { PanSlider(pan: binding(\.pan), label: "\(name) \(isLinked ? "balance" : "pan")") }
        } buttons: {
            MuteButton(title: "M", label: name, isOn: send.isMuted, isImplied: isSilent) {
                state.edit { $0[channel, mix].isMuted.toggle() }
            }
            SoloButton(label: name, isOn: send.isSoloed) { state.edit { $0[channel, mix].isSoloed.toggle() } }
            PairButton(pair: "\(channel - channel % 2 + 1)+\(channel - channel % 2 + 2)", isOn: isLinked) {
                state.edit { isLinked ? $0.unlink(channel: channel) : $0.link(channel: channel) }
            }
        } level: {
            Fader(db: binding(\.level), scale: .channel, label: name, isSilent: isSilent)
            FaderScale(scale: .channel)
            SourceMeters(state: state, sources: setup.sources(ofStrip: channel))
        } readout: {
            LevelField(db: binding(\.level), scale: .channel, label: name)
            SourcePeak(state: state, sources: setup.sources(ofStrip: channel))
        }
    }

    private func binding(_ value: WritableKeyPath<MixerSetup.Send, Double>) -> Binding<Double> {
        Binding { state.setup?[channel, mix][keyPath: value] ?? 0 }
            set: { new in state.edit { $0[channel, mix][keyPath: value] = new } }
    }
}

/// What feeds a channel; pairs of sources for a linked pair.
@MainActor
private struct ChannelSourceMenu: View {
    let state: MixerState
    let setup: MixerSetup
    let channel: Int

    var body: some View {
        let available = state.profile.matrixChannelSources.map { state.profile.signalSource(fromWireByte: $0.byte) }
        let current = setup.channels[channel].source
        SourceMenu(title: setup.sourceTitle(ofChannel: channel), label: "Source of channel \(channel + 1)") {
            Picker("Source", selection: Binding { current } set: { new in
                state.edit { $0.setStripSource(new, channel: channel) }
            }) {
                Text("Off").tag(SignalSource.off)
                if setup.isLinked(channel) {
                    ForEach(SignalSource.stereoPairs(in: available)) { Text($0.name).tag($0.left) }
                } else {
                    ForEach(available.filter { $0 != .off }) { Text($0.displayName).tag($0) }
                }
            }
            .pickerStyle(.inline).labelsHidden()
        }
    }
}

/// The hardware switches of the analog inputs (1-based) feeding a strip.
@MainActor
struct InputSwitches: View {
    let state: MixerState
    let inputs: [Int]

    var body: some View {
        toggle("INST", "Instrument level input", state.profile.impedanceChannels, state.instrumentInputs) {
            state.userSetImpedance(channel: $0, mode: $1 ? .instrument : .line)
        }
        toggle("PAD", "10 dB pad", state.profile.padChannels, state.paddedInputs) { state.userSetPad(channel: $0, on: $1) }
        toggle("HI", "High gain", state.profile.hiLoChannels, state.highGainInputs) { state.userSetHiLo(channel: $0, hi: $1) }
    }

    @ViewBuilder
    private func toggle(_ title: String, _ help: String, _ available: [Int], _ on: Set<Int>,
                        set: @escaping (Int, Bool) -> Void) -> some View {
        let inputs = inputs.filter(available.contains)
        if !inputs.isEmpty {
            let isOn = on.isSuperset(of: inputs)
            TagButton(title: title, help: help, isOn: isOn) { inputs.forEach { set($0, !isOn) } }
        }
    }
}

/// Meters of a strip.  Views of their own, so that only they are redrawn
/// with every reading.
@MainActor
private struct SourceMeters: View {
    let state: MixerState
    let sources: [SignalSource]

    var body: some View {
        HStack(spacing: 1) {
            ForEach(sources.indices, id: \.self) { side in
                let bus = sources[side].bus
                LevelMeter(db: state.peaks.level(for: bus, profile: state.profile),
                           peak: state.peaksMax.level(for: bus, profile: state.profile), scale: .channel)
                    .frame(width: sources.count > 1 ? 6 : 11)
            }
        }
        .help("Level before the fader")
    }
}

@MainActor
private struct SourcePeak: View {
    let state: MixerState
    let sources: [SignalSource]

    var body: some View {
        let peaks = sources.map { state.peaksMax.level(for: $0.bus, profile: state.profile) }
        PeakField(peak: peaks.max() ?? -.infinity) { sources.forEach { state.clearMaxPeak($0.bus) } }
    }
}

private extension SignalSource {
    /// The same signal as something an output or meter can name.
    var bus: MixBus { MixBus(rawValue: rawValue) ?? .off }
}
