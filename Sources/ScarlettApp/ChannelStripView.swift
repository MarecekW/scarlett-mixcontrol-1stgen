import SwiftUI
import ScarlettCore

/// A channel, or a linked pair of them, in one mix.
@MainActor
struct ChannelStripView: View {
    let state: MixerState
    /// What to draw.  Changes start from `state`, which can be newer.
    let setup: MixerSetup
    let channel: Int
    let mix: Int
    /// The strips on show, for selecting a range.
    let visible: [Int]
    /// Edit the name in the channel list; nil while that's closed.  With the
    /// list open, a click anywhere on the strip selects it.
    var editInList: ((Int) -> Void)?
    @State private var isTyping = false
    @State private var isEditing = false
    @Environment(\.hasCompactStrips) private var isCompact

    private var send: MixerSetup.Send { setup[channel, mix] }
    private var name: String { setup.title(ofChannel: channel) }

    var body: some View {
        let color = Palette.choice(setup.channels[channel].color)
        let isSilent = !setup.isAudible(channel: channel, bus: mix)
        let isLinked = setup.isLinked(channel)
        let isSelected = state.selection.contains(channel)
        let sources = setup.sources(ofStrip: channel)
        let menus = ChannelMenus(state: state, setup: setup, channel: channel, mix: mix)

        Strip(name: name, background: Palette.strip(color, isSilent: isSilent),
              number: setup.number(ofStrip: channel), isSelected: isSelected,
              clicked: editInList == nil ? nil : { state.clicked(channel, in: visible) }) {
            if isCompact {
                Text(setup.sourceTitle(ofChannel: channel)).font(.system(size: 10.5)).foregroundStyle(Palette.scaleText.color)
                    .lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
            } else {
                ChannelSourceMenu(state: state, setup: setup, channel: channel)
            }
        } tags: {
            InputSwitches(state: state, label: name, inputs: sources.compactMap(\.analogInput))
        } pan: {
            if setup.isStereoMix(mix) {
                SmallSlider.pan(Binding { state.setup?[channel, mix].pan ?? 0 } set: { new in
                    state.editSends(of: channel, mix: mix) { $0.pan = new }
                }, label: "\(name) \(isLinked ? "balance" : "pan")", editing: state.setEditing)
                .contextMenu { menus.pan }
                if isLinked {
                    SmallSlider.width(Binding { state.setup?[channel, mix].width ?? 1 } set: { new in
                        state.editSends(of: channel, mix: mix) { $0.width = new }
                    }, label: "\(name) stereo width", editing: state.setEditing)
                    .contextMenu { menus.width }
                }
            }
        } buttons: {
            MuteButton(title: "M", label: name, isOn: send.isMuted,
                       impliedBy: isSilent ? "Silenced by another solo" : nil) {
                state.toggleMute(channel: channel, mix: mix)
            }
            .contextMenu { menus.mute }
            SoloButton(label: name, isOn: send.isSoloed) {
                NSEvent.modifierFlags.contains(.option) ? state.soloOnly(channel: channel, mix: mix)
                                                       : state.toggleSolo(channel: channel, mix: mix)
            }
            .contextMenu { menus.solo }
            if !isCompact {
                PairButton(pair: MixerSetup.pairNumber(of: channel), isOn: isLinked) { state.toggleLink(channel: channel) }
                    .disabled(!setup.canLink(channel))
            }
        } level: {
            Fader(db: level, scale: .channel, label: name, isSilent: isSilent,
                  reset: { state.resetLevel(channel: channel, mix: mix) }, editing: state.setEditing)
                .contextMenu { menus.level { isTyping = true } }
            FaderScale(scale: .channel)
            SourceMeters(state: state, sources: sources)
        } readout: {
            LevelField(db: send.level, isTyping: $isTyping, scale: .channel, label: name) {
                state.resetLevel($0, channel: channel, mix: mix)
            }
            .id(mix)   // what's being typed belongs to the mix it was started in
            SourcePeak(state: state, sources: sources)
        } plate: {
            let plate = NamePlate(name: name, color: Palette.plate(color), isSelected: isSelected, isSilent: isSilent)
            if isCompact {
                plate.help(name).contextMenu { menus.name(edit: nil) }
            } else {
                Button(action: clickedName) { plate }
                    .buttonStyle(.plain)
                    .help("\(name). Click to select, double-click to edit.")
                    .contextMenu { menus.name(edit: edit) }
                    .popover(isPresented: $isEditing, arrowEdge: .top) {
                        ChannelEditor(state: state, setup: state.setup ?? setup, channel: channel, wantsName: .constant(true))
                    }
            }
        }
    }

    private var level: Binding<Double> {
        Binding { state.setup?[channel, mix].level ?? 0 } set: { state.setLevel($0, channel: channel, mix: mix) }
    }

    private func clickedName() {
        // Only mouse events have a click count; a key press raises an exception.
        if let event = NSApp.currentEvent, event.type == .leftMouseUp, event.clickCount > 1 { return edit() }
        state.clicked(channel, in: visible)
    }

    private func edit() {
        if !state.selection.contains(channel) { state.select(only: channel) }
        if let editInList { editInList(channel) } else { isEditing = true }
    }
}

/// What right-clicking the parts of a channel strip offers.  Applies to all
/// selected channels if this is one of them.
@MainActor
struct ChannelMenus {
    let state: MixerState
    let setup: MixerSetup
    let channel: Int
    let mix: Int

    private var otherMixes: [Int] { setup.mixTabs.filter { $0 != setup.mix(of: mix) } }

    @ViewBuilder
    func level(type: @escaping () -> Void) -> some View {
        Button("Reset to 0 dB") { state.resetLevel(channel: channel, mix: mix) }
        Button("Set Level…", action: type)
        Button("Turn Off (−∞)") { state.resetLevel(MixGain.floorDb, channel: channel, mix: mix) }
        copyMenu("Copy Level To", otherMixes) { $1.level = $0.level }
    }

    @ViewBuilder
    var pan: some View {
        ForEach([("Centre", 0.0), ("Hard Left", -1), ("Hard Right", 1)], id: \.0) { title, pan in
            Button(title) { state.editSends(of: channel, mix: mix) { $0.pan = pan } }
        }
        copyMenu("Copy To", otherMixes.filter(setup.isStereoMix)) { ($1.pan, $1.width) = ($0.pan, $0.width) }
    }

    @ViewBuilder
    var width: some View {
        ForEach([("Full Stereo", 1.0), ("Half", 0.5), ("Mono", 0)], id: \.0) { title, width in
            Button(title) { state.editSends(of: channel, mix: mix) { $0.width = width } }
        }
    }

    @ViewBuilder
    var mute: some View {
        Button("Mute in All Mixes") { state.setMuteInAllMixes(true, channel: channel) }
        Button("Unmute in All Mixes") { state.setMuteInAllMixes(false, channel: channel) }
        Divider()
        Button("Clear All Mutes in This Mix") { state.clearMutes(inMix: mix) }
    }

    @ViewBuilder
    var solo: some View {
        Button("Solo Only This") { state.soloOnly(channel: channel, mix: mix) }
        Button("Clear All Solos") { state.clearSolos(inMix: mix) }
    }

    /// Without `edit` for the menu bar panel, which has less.
    @ViewBuilder
    func name(edit: (() -> Void)?) -> some View {
        if let edit { Button("Name and Colour…", action: edit) }
        Button(setup.isLinked(channel) ? "Unlink Stereo Pair" : "Link as Stereo Pair") { state.toggleLink(channel: channel) }
            .disabled(!setup.canLink(channel))
        Button(state.isPinned(channel) ? "Unpin" : "Pin") { state.togglePin(channel: channel) }
        if edit != nil { Button("Hide") { state.setShown(false, channels: state.targets(of: channel)) } }
        Divider()
        Button("Reset Channel") { state.resetChannel(channel) }
        if edit != nil {
            let count = state.targets(of: channel).count
            Button(count > 1 ? "Remove \(count) Channels" : "Remove Channel") { state.removeChannels(channel) }
        }
    }

    private func copyMenu(_ title: String, _ mixes: [Int],
                          _ copy: @escaping (MixerSetup.Send, inout MixerSetup.Send) -> Void) -> some View {
        Menu(title) {
            Button("All Mixes") { state.copySends(of: channel, from: mix, to: mixes, copy) }
            Divider()
            ForEach(mixes, id: \.self) { other in
                Button(setup.title(ofMix: other)) { state.copySends(of: channel, from: mix, to: [other], copy) }
            }
        }
    }
}

/// What feeds a channel; pairs of sources for a linked pair.
@MainActor
private struct ChannelSourceMenu: View {
    let state: MixerState
    let setup: MixerSetup
    let channel: Int

    var body: some View {
        let available = state.profile.mixerInputs
        let current = setup.channels[channel].source
        SourceMenu(title: setup.sourceTitle(ofChannel: channel), label: "Source of channel \(channel + 1)") {
            Picker("Source", selection: Binding { current } set: { new in
                state.setStripSource(new, channel: channel)
            }) {
                if setup.isLinked(channel) {
                    ForEach(SignalSource.stereoPairs(in: available)) { Text($0.name).tag($0.left) }
                } else {
                    ForEach(available) { Text($0.displayName).tag($0) }
                }
            }
            .pickerStyle(.inline).labelsHidden()
            Divider()
            Button("Remove Channel") { state.edit { $0.removeStrip(channel) } }
        }
    }
}

/// The hardware switches of the analog inputs (1-based) feeding a strip.
@MainActor
struct InputSwitches: View {
    let state: MixerState
    let label: String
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
            TagButton(title: title, help: help, label: label, isOn: isOn) { inputs.forEach { set($0, !isOn) } }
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
        let peak = peaks.max() ?? -.infinity
        PeakField(peak: peak, isClipped: peak >= LevelText.clip) { sources.forEach { state.clearMaxPeak($0.bus) } }
    }
}
