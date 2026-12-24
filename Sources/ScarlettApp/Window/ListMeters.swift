import SwiftUI
import ScarlettCore

/// The loudest of some sources.
@MainActor
struct SourceListMeter: View {
    let state: MixerState
    let sources: [MixBus]

    var body: some View {
        ListMeter(state: state) { sources.map { state.peaks.level(for: $0, profile: state.profile) }.max() ?? -.infinity }
            // Another source starts empty, not with the level of the last one.
            .id(sources)
    }
}

/// Both sides of an output pair, after its fader.
@MainActor
struct OutputListMeters: View {
    let state: MixerState
    let pair: MixerState.OutputPair

    var body: some View {
        VStack(spacing: 2) {
            ForEach(pair.outputs, id: \.wValue) { output in
                ListMeter(state: state) { state.outputLevel(output.wValue, in: state.peaks) }
            }
        }
        .help("Level after the fader")
    }
}
