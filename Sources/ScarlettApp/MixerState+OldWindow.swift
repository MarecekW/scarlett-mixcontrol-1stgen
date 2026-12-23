import ScarlettCore

/// What the old window and panel call.  Goes away with them in phase 4.
extension MixerState {
    private var shown: MixerSetup { setup ?? MixerSetup(profile: profile) }

    var connectionError: String? {
        if case .disconnected(let reason) = connection { return reason }
        return nil
    }

    var matrixBuses: [MixBus] { profile.matrixOutputBuses }
    var stereoPairCount: Int { profile.stereoPairCount }
    var selectedBus: MixBus {
        get { .fromMatrixIndex(selectedMix) }
        set { selectedMix = newValue.matrixIndex ?? 0 }
    }
    static func pairIndex(of bus: MixBus) -> Int { bus.stereoPairIndex ?? 0 }
    static func mixPairName(_ pair: Int) -> String { "Mix M\(pair * 2 + 1)/M\(pair * 2 + 2)" }

    var matrixSourceOptions: [SignalSource] {
        profile.matrixChannelSources.map { profile.signalSource(fromWireByte: $0.byte) }
    }
    var routerPickerOptions: [MixBus] {
        profile.routerPickerSources.map { profile.mixBus(fromWireByte: $0.byte) }
    }

    var mixerSources: [SignalSource] { shown.channels.map(\.source) }
    var mixerNames: [String] { shown.channels.map(\.name) }
    var mixerMutes: [Bool] { shown.channels.indices.map { shown[$0, selectedMix].isMuted } }
    var mixerSolos: [Bool] { shown.channels.indices.map { shown[$0, selectedMix].isSoloed } }
    var mixerLevels: [[Double]] {
        shown.channels.indices.map { ch in (0..<stereoPairCount).map { shown[ch, $0 * 2].level } }
    }
    var mixerPans: [[Double]] {
        shown.channels.indices.map { ch in (0..<stereoPairCount).map { shown[ch, $0 * 2].pan } }
    }
    var routes: [UInt16: MixBus] { shown.outputs }
    func route(forOutput output: UInt16) -> MixBus { shown.outputs[output] ?? .off }
    func isLinked(_ channel: Int) -> Bool { shown.isLinked(channel) }

    func userSetMixerLevel(channel: Int, pair: Int, level: Double) { edit { $0[channel, pair * 2].level = level } }
    func userSetMixerPan(channel: Int, pair: Int, pan: Double) {
        edit { $0[channel, pair * 2].pan = abs(pan) < 0.04 ? 0 : pan }
    }
    func userToggleMixerMute(channel: Int) { edit { $0[channel, selectedMix].isMuted.toggle() } }
    func userToggleMixerSolo(channel: Int) { edit { $0[channel, selectedMix].isSoloed.toggle() } }
    func userToggleLink(channel: Int) {
        edit { $0.isLinked(channel) ? $0.unlink(channel: channel) : $0.link(channel: channel) }
    }
    func userSetMixerSource(channel: Int, source: SignalSource) { edit { $0.setSource(source, channel: channel) } }
    func userSetChannelName(channel: Int, name: String) { edit { $0.channels[channel].name = name } }
    func userSetRoute(wValue: UInt16, to source: MixBus) { edit { $0.outputs[wValue] = source } }
    func userCopyMixPair(from source: Int, to destination: Int) {
        edit { $0.copyMix(from: source * 2, to: destination * 2) }
    }
    func userResetRoutingAndMatrix() { userLoadStandardSetup() }

    var impedance1: Impedance { instrumentInputs.contains(1) ? .instrument : .line }
    var impedance2: Impedance { instrumentInputs.contains(2) ? .instrument : .line }
    var hi3: Bool { highGainInputs.contains(3) }
    var hi4: Bool { highGainInputs.contains(4) }
    var padStates: [Int: Bool] { Dictionary(uniqueKeysWithValues: paddedInputs.map { ($0, true) }) }
    var captureRoutes: [Int: MixBus] { usbInputs }
    func clearMaxPeak(forSource source: SignalSource) { clearMaxPeak(MixBus(rawValue: source.rawValue) ?? .off) }
}
