import SwiftUI
import ScarlettCore

/// One tab for each mix, and what works on the whole mixer.
@MainActor
struct MixTabs: View {
    let state: MixerState
    let setup: MixerSetup
    let mix: Int
    @Binding var showsList: Bool

    var body: some View {
        HStack(alignment: .bottom, spacing: 2) {
            IconButton(symbol: "sidebar.left", label: showsList ? "Hide channel list" : "Show channel list",
                       color: showsList ? Palette.pin : Palette.secondaryText) { showsList.toggle() }
                .padding(.trailing, 6).padding(.bottom, 6)
            ScrollViewReader { scroller in
                ScrollView(.horizontal) {
                    HStack(alignment: .bottom, spacing: 2) {
                        ForEach(setup.mixTabs, id: \.self) { tab in
                            MixTab(state: state, setup: setup, mix: tab, isCurrent: tab == mix).id(tab)
                        }
                    }
                    .frame(height: 33, alignment: .bottom)
                }
                .scrollIndicators(.never).scrollBounceBehavior(.basedOnSize)
                .frame(height: 33)
                .onChange(of: mix, initial: true) { scroller.scrollTo(mix) }
            }
            HStack(spacing: 8) {
                Button("Clear peaks") { state.clearMaxPeaks() }.buttonStyle(BarButtonStyle())
                MuteAllButton(state: state)
            }
            .fixedSize()
            .padding(.leading, 6).padding(.bottom, 6)
        }
        .padding(.horizontal, 8)
        .frame(height: 36, alignment: .bottom)
        .background(Palette.tabRow.color)
        .overlay(alignment: .bottom) { Rectangle().fill(setup.color(ofMix: mix).color).frame(height: 3).offset(y: 3) }
        .padding(.bottom, 3)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Mixes")
    }
}

@MainActor
private struct MixTab: View {
    let state: MixerState
    let setup: MixerSetup
    let mix: Int
    let isCurrent: Bool
    @State private var isEditing = false
    @State private var asksToJoin = false

    private var pair: Int { mix / 2 }
    private var isStereo: Bool { setup.isStereoMix(mix) }
    private var name: String { setup.title(ofMix: mix) }
    private var choice: RouteChoice { setup.choice(ofMix: mix) }

    var body: some View {
        let color = setup.color(ofMix: mix)
        HStack(spacing: 0) {
            Button { state.selectedMix = mix } label: {
                HStack(spacing: 6) {
                    Circle().fill((isCurrent ? Palette.white : color).color).frame(width: 7, height: 7)
                    Text(name).font(.system(size: isCurrent ? 12.5 : 11, weight: isCurrent ? .semibold : .regular))
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    if state.monoMixPairs.contains(pair) { mark("MONO", "This mix is played in mono") }
                    if state.hasHiddenSolo(inMix: mix) { mark("S", "A hidden channel is soloed") }
                }
                .padding(.leading, 10).padding(.trailing, isCurrent ? 2 : 8)
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(plays.isEmpty ? "Not routed to an output" : "Plays on \(plays.formatted(.list(type: .and)))")
            .accessibilityAddTraits(isCurrent ? .isSelected : [])
            if isCurrent {
                Button { isEditing = true } label: {
                    Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold))
                        .frame(width: 22).frame(maxHeight: .infinity).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Edit \(name)")
            }
        }
        .foregroundStyle((isCurrent ? Palette.white : Palette.secondaryText).color)
        // A mono mix is half a stereo one, also in width.
        .frame(minWidth: isStereo ? 118 : 76, maxWidth: isStereo ? 190 : 130).fixedSize(horizontal: true, vertical: false)
        .frame(height: isCurrent ? 33 : 27)
        .background((isCurrent ? color.over(Palette.shade, 0.78) : Palette.tab).color)
        .clipShape(UnevenRoundedRectangle(topLeadingRadius: 4, topTrailingRadius: 4))
        .contextMenu { menu }
        .popover(isPresented: $isEditing, arrowEdge: .bottom) {
            MixEditor(state: state, setup: state.setup ?? setup, mix: mix)
        }
        .confirmationDialog("Join \(setup.title(ofMix: pair * 2)) and \(setup.title(ofMix: pair * 2 + 1))?",
                            isPresented: $asksToJoin) {
            Button("Join") { join() }
        } message: {
            Text("The stereo mix gets the settings of \(setup.title(ofMix: pair * 2)). You can undo this.")
        }
    }

    private var plays: [String] {
        state.physicalOutputGroups.filter { state.routeChoice(ofPair: $0) == choice }.map(\.label)
    }

    private func mark(_ text: String, _ help: String) -> some View {
        Text(text).font(.system(size: 9, weight: .semibold)).foregroundStyle(Palette.onLight.color)
            .padding(.horizontal, 3).frame(height: 13)
            .background((text == "S" ? Palette.solo : Palette.tag).color)
            .clipShape(RoundedRectangle(cornerRadius: 2))
            .help(help).accessibilityLabel(help)
    }

    private func join() { state.edit { $0.joinMix(pair: pair) } }

    @ViewBuilder
    private var menu: some View {
        Button("Name and Colour…") {
            state.selectedMix = mix
            isEditing = true
        }
        Menu("Plays On") {
            ForEach(state.physicalOutputGroups, id: \.label) { MixDestination(state: state, choice: choice, pair: $0) }
        }
        Menu("Copy Mix To") {
            ForEach(setup.mixesLike(mix), id: \.self) { other in
                Button(setup.title(ofMix: other)) { state.edit { $0.copyMix(from: mix, to: other) } }
            }
        }
        Divider()
        if isStereo {
            Toggle("Play in Mono", isOn: Binding { state.monoMixPairs.contains(pair) } set: { state.setMono($0, mixPair: pair) })
            Button("Split into Two Mono Mixes") { state.edit { $0.splitMix(pair: pair) } }
        } else {
            Button("Join as One Stereo Mix") { setup.joiningLosesSettings(pair: pair) ? asksToJoin = true : join() }
        }
        Divider()
        Button("Reset All Levels") { state.edit { setup in for strip in setup.strips { setup[strip, mix].level = 0 } } }
        Button("Clear Mutes") { state.clearMutes(inMix: mix) }
        Button("Clear Solos") { state.clearSolos(inMix: mix) }
    }
}

/// Whether an output pair plays a mix.
@MainActor
private struct MixDestination: View {
    let state: MixerState
    let choice: RouteChoice
    let pair: MixerState.OutputPair

    var body: some View {
        Toggle(pair.label, isOn: Binding { state.routeChoice(ofPair: pair) == choice } set: {
            state.setRoute($0 ? choice : .off, ofPair: pair)
        })
    }
}

/// Name, colour and outputs of a mix.
@MainActor
private struct MixEditor: View {
    let state: MixerState
    let setup: MixerSetup
    let mix: Int

    var body: some View {
        let choice = setup.choice(ofMix: mix)
        VStack(alignment: .leading, spacing: 8) {
            NameField(name: setup.mixes[mix].name, placeholder: setup.title(ofMix: mix), label: "Mix name") { new in
                state.edit { $0.mixes[mix].name = new }
            }
            ColorChoice(selected: setup.colorIndex(ofMix: mix)) { new in state.edit { $0.mixes[mix].color = new } }
            Text("Plays on").foregroundStyle(Palette.secondaryText.color)
            ForEach(state.physicalOutputGroups, id: \.label) { pair in
                let current = state.routeChoice(ofPair: pair)
                HStack {
                    MixDestination(state: state, choice: choice, pair: pair).toggleStyle(.checkbox)
                    Spacer(minLength: 8)
                    if current != choice, current != .off {
                        Text(setup.title(of: current)).foregroundStyle(Palette.secondaryText.color).lineLimit(1)
                    }
                }
            }
            Text("Ticking an output replaces what it plays now.").font(.system(size: 11))
                .foregroundStyle(Palette.secondaryText.color)
            let others = setup.mixesLike(mix)
            if !others.isEmpty {
                Text("Copy this mix to").foregroundStyle(Palette.secondaryText.color)
                LazyVGrid(columns: [GridItem(spacing: 4), GridItem()], spacing: 4) {
                    ForEach(others, id: \.self) { other in
                        Button(setup.title(ofMix: other)) {
                            state.edit { $0.copyMix(from: mix, to: other) }
                            state.selectedMix = other
                        }
                        .buttonStyle(BarButtonStyle(fillsWidth: true))
                    }
                }
            }
        }
        .font(.system(size: 12))
        .foregroundStyle(Palette.text.color)
        .padding(10)
        .frame(width: 230)
    }
}

extension MixerSetup {
    /// Other mixes that can take a copy of this one: stereo or mono as it is.
    func mixesLike(_ mix: Int) -> [Int] {
        mixTabs.filter { $0 != self.mix(of: mix) && isStereoMix($0) == isStereoMix(mix) }
    }
}
