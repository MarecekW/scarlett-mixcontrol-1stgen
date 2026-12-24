import AppKit
import SwiftUI
import ScarlettCore

/// The interface itself: what it is, its clock, what it stores, and what
/// happened to the connection.
@MainActor
struct DevicePage: View {
    let state: MixerState

    var body: some View {
        GeometryReader { geometry in
            let isWide = geometry.size.width > 1050
            HStack(alignment: .top, spacing: 10) {
                column(isWide) { IdentityCard(state: state); ClockCard(state: state); CompatibilityCard() }
                column(isWide) { ConnectionCard(state: state); StoredSettingsCard(state: state) }
                EventLog(state: state)
            }
            .padding(10)
        }
        .font(.system(size: 12))
    }

    private func column(_ isWide: Bool, @ViewBuilder _ cards: () -> some View) -> some View {
        ScrollView { VStack(spacing: 10, content: cards) }
            .frame(width: isWide ? 290 : 236)
    }
}

// MARK: - Cards

private struct Card<Header: View, Content: View>: View {
    @ViewBuilder let header: Header
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) { header }.fontWeight(.semibold).lineLimit(1)
                .padding(.horizontal, 12)
                .frame(maxWidth: .infinity, minHeight: 32, alignment: .leading)
                .background(Palette.groupHeading.color)
                .overlay(alignment: .bottom) { Palette.line.color.frame(height: 1) }
            content
        }
        .background(Palette.list.color)
        .clipShape(RoundedRectangle(cornerRadius: 5))
        .overlay { RoundedRectangle(cornerRadius: 5).strokeBorder(Palette.line.color) }
    }
}

private struct CardRows<Rows: View>: View {
    @ViewBuilder let rows: Rows
    var body: some View { VStack(spacing: 0) { rows }.padding(.horizontal, 12).padding(.vertical, 3) }
}

private struct CardRow<Value: View>: View {
    let label: String
    @ViewBuilder let value: Value

    var body: some View {
        HStack(spacing: 12) {
            Text(label).foregroundStyle(Palette.secondaryText.color)
            Spacer(minLength: 0)
            value
        }
        .lineLimit(1)
        .frame(minHeight: 26)
    }
}

extension CardRow where Value == AnyView {
    init(_ label: String, _ text: String, color: RGB = Palette.text) {
        self.init(label: label) {
            AnyView(Text(text).foregroundStyle(color.color).textSelection(.enabled).help(text)
                .accessibilityLabel("\(label): \(text)"))
        }
    }
}

private struct CardNote: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text).font(.system(size: 11)).foregroundStyle(Palette.secondaryText.color)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// Under the rows of a card.
    var underRows: some View { padding(.horizontal, 12).padding(.top, 2).padding(.bottom, 9) }
}

// MARK: - What it is

@MainActor
private struct IdentityCard: View {
    let state: MixerState

    var body: some View {
        let profile = state.knownProfile, isConnected = state.isConnected
        Card {
            Text(state.modelTitle).font(.system(size: 14))
            Spacer(minLength: 0)
            Circle().fill((isConnected ? Palette.connected : Palette.inactive).color).frame(width: 6, height: 6)
            Text(isConnected ? "Connected" : state.notConnectedText).font(.system(size: 11)).fontWeight(.regular)
        } content: {
            CardRows {
                CardRow("Generation", "1st Gen")
                CardRow(label: "Firmware") { FirmwareVersion(state: state) }
                CardRow("Serial", isConnected ? state.serial ?? "Not available on this unit" : "—")
                CardRow("Vendor", "Focusrite (0x1235)")
                CardRow("Product", profile.map { String(format: "0x%04X", $0.productID) } ?? "—")
                CardRow("Inputs and outputs", profile.map { "\($0.captureChannelCount) in, \($0.physicalOutputs.count) out" } ?? "—")
            }
        }
    }
}

/// With a hint if there's a newer one.  Only Focusrite's own app can install
/// it, and one that fails could break the interface, so it's no more than that.
@MainActor
private struct FirmwareVersion: View {
    let state: MixerState
    @State private var showsNote = false

    var body: some View {
        let version = state.isConnected ? state.firmware : nil
        Text(version.map(String.init) ?? (state.isConnected ? "Unknown" : "—")).textSelection(.enabled)
        if let version, version < state.profile.latestFirmware {
            Button { showsNote = true } label: {
                Text("\(String(state.profile.latestFirmware)) available \(Image(systemName: "info.circle"))")
                    .foregroundStyle(Palette.secondaryText.color).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { showsNote = $0 }
            .popover(isPresented: $showsNote, arrowEdge: .bottom) {
                Text("An update is available through Focusrite's original MixControl app.")
                    .font(.system(size: 12)).fixedSize().padding(10)
            }
        }
    }
}

@MainActor
private struct ClockCard: View {
    let state: MixerState

    var body: some View {
        Card { Text("Clock") } content: {
            CardRows {
                row("Source", state.clock.displayName, state.profile.clockSources, state.clock, \.displayName, state.userSetClock)
                row("Sample rate", MixerState.title(ofSampleRate: state.sampleRate), MixerState.sampleRates, state.sampleRate,
                    MixerState.title(ofSampleRate:), state.userSetSampleRate)
                if state.isConnected {
                    CardRow("Sync", state.syncLocked ? "Locked" : "No lock",
                            color: state.syncLocked ? Palette.connected : Palette.meterMid)
                } else {
                    CardRow("Sync", "—")
                }
            }
            CardNote("Use the same sample rate in your DAW. Changing it interrupts audio.").underRows
        }
    }

    private func row<Option: Hashable>(_ label: String, _ title: String, _ options: [Option], _ current: Option,
                                       _ name: @escaping (Option) -> String, _ set: @escaping (Option) -> Void) -> some View {
        CardRow(label: label) {
            SourceMenu(title: title, label: label, showsArrow: true) {
                Picker(label, selection: Binding(get: { current }, set: set)) {
                    ForEach(options, id: \.self) { Text(name($0)).tag($0) }
                }
                .pickerStyle(.inline).labelsHidden()
            }
            .frame(width: 110, height: 21)
            .disabled(!state.isConnected)
        }
    }
}

// MARK: - What it stores

@MainActor
private struct StoredSettingsCard: View {
    let state: MixerState
    @State private var asksToSave = false
    @State private var asksToLoad = false
    @State private var asksToReset = false
    @State private var isSaving = false
    /// Of the last action, shown until the setup is changed.
    @State private var result: (text: String, isProblem: Bool, setup: MixerSetup?)?

    var body: some View {
        Card { Text("Stored settings") } content: {
            VStack(alignment: .leading, spacing: 6) {
                CardNote("Save the current mix in the interface to use it without a computer.")
                Button(isSaving ? "Saving…" : "Save to interface") { asksToSave = true }
                    .disabled(isSaving)
                Button("Load from interface") { state.setup == nil ? load() : (asksToLoad = true) }
                    .help("Read again what other software or a restart changed. The event log says what this model can report.")
                Button("Send settings again") {
                    state.userSendAgain()
                    show("Sent")
                }
                    .disabled(state.setup == nil)
                    .help("Mixer, routing and DAW inputs, if other software changed them")
                Button("Reset routing and mixer") { asksToReset = true }
                    .buttonStyle(BarButtonStyle(kind: .danger, fillsWidth: true))
                if let result, result.setup == state.setup {
                    Text(result.text).font(.system(size: 11))
                        .foregroundStyle((result.isProblem ? Palette.meterHigh : Palette.connected).color)
                }
            }
            .buttonStyle(BarButtonStyle(fillsWidth: true))
            .padding(12)
            .disabled(!state.isConnected)
        }
        .confirmationDialog("Save to the interface?", isPresented: $asksToSave) {
            Button("Save", action: save)
        } message: {
            Text("The interface starts up with these settings from then on, instead of those stored in it now. "
                 + "Its memory wears a little with every save, so there's no need to save each change.\(warning)")
        }
        .confirmationDialog("Load from the interface?", isPresented: $asksToLoad) {
            Button("Load", action: load)
        } message: {
            Text("What other software or a restart changed is read again. If this model can report its mixer and "
                 + "routing, they replace the ones here. You can't undo this.")
        }
        .onChange(of: state.connection) { result = nil }
        .confirmationDialog("Reset routing and mixer?", isPresented: $asksToReset) {
            Button("Reset", role: .destructive) { state.userLoadStandardSetup() }
        } message: {
            Text("Channels, mixes, outputs and DAW inputs go back to the standard setup, and their names are cleared. "
                 + "Output volumes, input switches and the clock stay. "
                 + (state.setup == nil ? "The app can't read how the interface is set now, so you can't undo this."
                                       : "You can undo this."))
        }
    }

    private var warning: String {
        var warnings: [String] = []
        if state.masterMuted { warnings.append("Every output is muted now, and is stored muted.") }
        if state.frontPanelMutes { warnings.append("Monitor is muted on the front panel, and is stored silent.") }
        if !state.masterMuted, state.outputMutes.values.contains(true) { warnings.append("Some outputs are muted now, and are stored muted.") }
        if !state.monoMixPairs.isEmpty { warnings.append("Mono is on, and is stored too.") }
        if !state.frontPanelMutes, state.dimEnabled || state.frontPanelDims {
            warnings.append("Dim is on, so Monitor is stored \(Int(MixerState.dimDb)) dB lower.")
        }
        return warnings.isEmpty ? "" : "\n\n" + warnings.joined(separator: " ")
    }

    private func load() {
        state.userLoadFromDevice() ? show("Reloaded") : show("Couldn't load. See the event log.", isProblem: true)
    }

    private func save() {
        isSaving = true
        result = nil
        Task {
            await state.saveToFlash() ? show("Saved") : show("Saving failed. See the event log.", isProblem: true)
            isSaving = false
        }
    }

    private func show(_ text: String, isProblem: Bool = false) { result = (text, isProblem, state.setup) }
}

// MARK: - How it's connected

@MainActor
private struct ConnectionCard: View {
    let state: MixerState

    var body: some View {
        Card { Text("Connection") } content: {
            CardRows {
                CardRow("Status", state.isConnected ? "Connected via USB" : "Not connected",
                        color: state.isConnected ? Palette.connected : Palette.meterMid)
                CardRow("Class", "USB Audio Class 2.0")
                CardRow("Audio path", "macOS (usbaudiod)")
                CardRow("MIDI path", "macOS (MIDIServer)")
                CardRow("Mixer control", "This app (endpoint 0)")
                CardRow("Last error", state.deviceEvents.first { $0.severity == .error }?.message ?? "None")
            }
            CardNote("No Focusrite driver is needed. macOS handles audio and MIDI, and this app only controls the mixer.").underRows
        }
    }
}

private struct CompatibilityCard: View {
    var body: some View {
        // Confirmed ones first.
        let models = DeviceProfile.supported.filter { !$0.isExperimental } + DeviceProfile.supported.filter(\.isExperimental)
        Card { Text("Compatibility") } content: {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 62), spacing: 5)], spacing: 5) {
                ForEach(models, id: \.productID) { model in
                    let color = (model.isExperimental ? Palette.meterMid : Palette.connected).color
                    HStack(spacing: 5) {
                        Circle().fill(model.isExperimental ? .clear : color).strokeBorder(color, lineWidth: 1.5)
                            .frame(width: 7, height: 7)
                        Text(model.modelName.replacingOccurrences(of: "Scarlett ", with: ""))
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityElement(children: .combine)
                    .accessibilityValue(model.isExperimental ? "Beta" : "Confirmed")
                }
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            CardNote("Green is confirmed on hardware. A yellow ring is beta and needs an owner to confirm it. "
                     + "2nd, 3rd and 4th Gen Scarletts and Saffire interfaces work differently and aren't supported.").underRows
        }
    }
}

// MARK: - What happened

@MainActor
private struct EventLog: View {
    let state: MixerState
    @State private var showsProblemsOnly = false

    var body: some View {
        let problems = state.deviceEvents.filter { $0.severity != .info }
        let events = showsProblemsOnly ? problems : state.deviceEvents
        Card {
            Text("Event log")
            Spacer(minLength: 0)
            filter("All \(state.deviceEvents.count)", problemsOnly: false)
            filter("Problems \(problems.count)", problemsOnly: true)
            Button("Copy log") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(state.logText, forType: .string)
            }
            .buttonStyle(BarButtonStyle()).padding(.leading, 6)
            .help("To paste into a bug report. The serial number isn't in it.")
            Button("Clear") { state.clearDeviceEvents() }.buttonStyle(BarButtonStyle())
        } content: {
            row("Time", "Level", "Area", "Event").foregroundStyle(Palette.secondaryText.color)
            Palette.line.color.frame(height: 1)
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(events) { event in
                        row(event.time, event.severity.title, event.category, event.message, color: event.severity.color)
                            .textSelection(.enabled)
                        Palette.line.color.frame(height: 1)
                    }
                    if events.isEmpty { Text("No events").foregroundStyle(Palette.secondaryText.color).padding(12) }
                }
            }
        }
        .font(.system(size: 11))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func filter(_ title: String, problemsOnly: Bool) -> some View {
        let isOn = showsProblemsOnly == problemsOnly
        return Button(title) { showsProblemsOnly = problemsOnly }
            .buttonStyle(BarButtonStyle(kind: isOn ? .lit : .normal))
            .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private func row(_ time: String, _ level: String, _ area: String, _ event: String, color: RGB = Palette.secondaryText) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(time).monospacedDigit().foregroundStyle(Palette.secondaryText.color).frame(width: 56, alignment: .leading)
            Text(level).foregroundStyle(color.color).frame(width: 50, alignment: .leading)
            Text(area).foregroundStyle(Palette.secondaryText.color).frame(width: 66, alignment: .leading)
            Text(event).frame(maxWidth: .infinity, alignment: .leading).fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 12).padding(.vertical, 5)
        .accessibilityElement(children: .combine)
    }
}

private extension DeviceEvent {
    var time: String { timestamp.formatted(.verbatim(
        "\(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)):\(minute: .twoDigits):\(second: .twoDigits)",
        timeZone: .current, calendar: .current)) }
}

extension MixerState {
    /// For a bug report, so without the serial number.
    var logText: String {
        let system = ProcessInfo.processInfo.operatingSystemVersionString
        let model = isConnected ? "\(profile.modelName), firmware \(firmware.map(String.init) ?? "unknown")"
            : "\(notConnectedText)\(connection == .waiting ? "" : ", \(modelTitle)")"
        let header = "\(model), "
            + "Scarlett MixControl \(AppInfo.displayVersion), macOS \(system)"
        return ([header] + deviceEvents.map { "\($0.time)  \($0.severity.title)  \($0.category)  \($0.message)" })
            .joined(separator: "\n")
    }
}
