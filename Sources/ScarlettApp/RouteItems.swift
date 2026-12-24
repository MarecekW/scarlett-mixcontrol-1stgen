import SwiftUI
import ScarlettCore

/// Menu items that choose what a pair of outputs plays, as one stereo source
/// or each side on its own.
struct RouteItems: View {
    let setup: MixerSetup
    let profile: DeviceProfile
    let choice: RouteChoice
    let choose: (RouteChoice) -> Void

    var body: some View {
        let pairs = SignalSource.stereoPairs(in: profile.routableSources.compactMap { SignalSource(rawValue: $0.rawValue) })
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
        Menu("Left") {
            SingleSourceItems(setup: setup, profile: profile, current: choice.sides.left) {
                choose(setup.routeChoice(left: $0, right: choice.sides.right))
            }
        }
        Menu("Right") {
            SingleSourceItems(setup: setup, profile: profile, current: choice.sides.right) {
                choose(setup.routeChoice(left: choice.sides.left, right: $0))
            }
        }
    }
}

/// Menu items that choose one source, for one side of a pair or a USB input.
struct SingleSourceItems: View {
    let setup: MixerSetup
    let profile: DeviceProfile
    /// nil: not known.
    let current: MixBus?
    let choose: (MixBus) -> Void

    var body: some View {
        let sources = profile.routableSources
        let mixes = sources.filter { $0.matrixIndex != nil }
        let playback = sources.filter { SignalSource(rawValue: $0.rawValue)?.isPlayback == true }
        Picker("Source", selection: Binding(get: { current }, set: { if let new = $0 { choose(new) } })) {
            Text("Off").tag(MixBus?.some(.off))
            Section("Inputs") { items(sources.filter { !mixes.contains($0) && !playback.contains($0) }) }
            Section("Mixes") { items(mixes) }
            Section("Playback") { items(playback) }
        }
        .pickerStyle(.inline).labelsHidden()
    }

    private func items(_ sources: [MixBus]) -> some View {
        ForEach(sources) { Text(setup.titleWithName(of: $0)).tag(MixBus?.some($0)) }
    }
}

private extension DeviceProfile {
    /// Everything outputs and USB inputs can be fed with, except Off.
    var routableSources: [MixBus] { routerSources.map { mixBus(fromWireByte: $0.byte) } }
}

extension MixerSetup {
    /// "Analog 1 · Vocal" for a source on a channel with a name.
    func titleWithName(of source: MixBus?) -> String {
        guard let strip = strip(with: source), !channels[strip].name.isEmpty else { return title(ofSide: source) }
        return "\(title(ofSide: source)) · \(channels[strip].name)"
    }

    /// Of the mix, or the channel with the source.
    func color(ofSource source: MixBus?) -> RGB? {
        if let bus = source?.matrixIndex { return color(ofMix: bus) }
        return strip(with: source).flatMap { Palette.choice(channels[$0].color) }
    }
}
