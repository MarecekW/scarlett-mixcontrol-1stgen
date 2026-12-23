import SwiftUI
import ScarlettCore

// Views of their own, so that only they are redrawn with every reading.

/// The loudest of some sources.
@MainActor
struct SourceListMeter: View {
    let state: MixerState
    let sources: [MixBus]

    var body: some View {
        ListMeter(db: sources.map { state.peaks.level(for: $0, profile: state.profile) }.max() ?? -.infinity)
    }
}

/// Both sides of an output pair, after its fader.
@MainActor
struct OutputListMeters: View {
    let state: MixerState
    let pair: MixerState.OutputPair

    var body: some View {
        VStack(spacing: 2) {
            ForEach(pair.outputs, id: \.wValue) { ListMeter(db: state.outputLevel($0.wValue, in: state.peaks)) }
        }
        .help("Level after the fader")
    }
}
