import SwiftUI
import ScarlettCore

// The Routing and Device pages of the old window.  Phase 5 replaces them.

enum SampleRateOption: UInt32, CaseIterable, Identifiable {
    case hz44100 = 44100
    case hz48000 = 48000
    case hz88200 = 88200
    case hz96000 = 96000

    var id: UInt32 { rawValue }
    var displayName: String {
        switch self {
        case .hz44100: return "44.1 kHz"
        case .hz48000: return "48 kHz"
        case .hz88200: return "88.2 kHz"
        case .hz96000: return "96 kHz"
        }
    }
}

// MARK: - Routing pane

@MainActor
struct RoutingView: View {
    @Bindable var state: MixerState

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Routing").font(.title2).bold().foregroundStyle(Theme.textPrimary)
                    Spacer()
                    Text("Each output picks ONE source. Combine sources first in the Mixer (M1–M\(state.profile.mixBusCount)) and route those here.")
                        .font(.caption).foregroundStyle(Theme.textSecondary)
                        .multilineTextAlignment(.trailing).frame(maxWidth: 380)
                }

                Panel(title: "Output assignments") {
                    VStack(spacing: 8) {
                        ForEach(state.physicalOutputGroups, id: \.label) { group in
                            let left = group.outputs.first(where: { $0.isLeft })
                            let right = group.outputs.first(where: { !$0.isLeft })
                            if let left, let right {
                                stereoRouteRow(
                                    group.label,
                                    group.outputs.map(\.displayName).joined(separator: " + "),
                                    left.wValue,
                                    right.wValue
                                )
                            }
                        }
                    }
                }

                Panel(title: "USB capture (what your DAW sees)") {
                    VStack(spacing: 8) {
                        let capturePairs = (state.visibleUSBInputCount + 1) / 2
                        ForEach(0..<capturePairs, id: \.self) { pair in
                            stereoCaptureRow(
                                "DAW input \(pair*2 + 1)+\(pair*2 + 2)",
                                "Capture channels \(pair*2 + 1) (L) and \(pair*2 + 2) (R)",
                                pair*2, pair*2 + 1
                            )
                        }
                    }
                }

                Text("Tip: the app remembers your routing, because the interface can't always report it.")
                    .font(.caption).foregroundStyle(Theme.textSecondary)
            }
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Theme.background)
    }
}

extension RoutingView {

    fileprivate func stereoRouteRow(_ title: String, _ subtitle: String, _ leftW: UInt16, _ rightW: UInt16) -> some View {
        HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.bold()).foregroundStyle(Theme.textPrimary)
                Text(subtitle).font(.caption).foregroundStyle(Theme.textSecondary)
            }
            .frame(width: 220, alignment: .leading)

            routePicker(label: "L", wValue: leftW)
            routePicker(label: "R", wValue: rightW)
            Spacer(minLength: 0)
        }
        .padding(10)
        .background(Theme.panelRaised)
        .clipShape(RoundedRectangle(cornerRadius: 5))
    }

    fileprivate func routePicker(label: String, wValue: UInt16) -> some View {
        HStack(spacing: 6) {
            Text(label).font(.caption.monospacedDigit()).foregroundStyle(Theme.textSecondary).frame(width: 12)
            ThemedMenuPicker(
                options: state.routerPickerOptions,
                displayName: { $0.displayName },
                selection: Binding(
                    get: { state.routes[wValue] ?? .off },
                    set: { state.userSetRoute(wValue: wValue, to: $0) }
                ),
                width: 150
            )
        }
    }

    fileprivate func stereoCaptureRow(_ title: String, _ subtitle: String, _ leftCh: Int, _ rightCh: Int) -> some View {
        HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.bold()).foregroundStyle(Theme.textPrimary)
                Text(subtitle).font(.caption).foregroundStyle(Theme.textSecondary)
            }
            .frame(width: 220, alignment: .leading)
            capturePicker(label: "L", channel: leftCh)
            capturePicker(label: "R", channel: rightCh)
            Spacer(minLength: 0)
        }
        .padding(10)
        .background(Theme.panelRaised)
        .clipShape(RoundedRectangle(cornerRadius: 5))
    }

    fileprivate func capturePicker(label: String, channel: Int) -> some View {
        HStack(spacing: 6) {
            Text(label).font(.caption.monospacedDigit()).foregroundStyle(Theme.textSecondary).frame(width: 12)
            ThemedMenuPicker(
                options: state.routerPickerOptions,
                displayName: { $0.displayName },
                selection: Binding(
                    get: { state.captureRoutes[channel] ?? .off },
                    set: { state.userSetCaptureRoute(channel: channel, to: $0) }
                ),
                width: 150
            )
        }
    }
}

// MARK: - Device pane

@MainActor
struct DeviceView: View {
    @Bindable var state: MixerState
    @State private var confirmReset = false

    private func compatRow(symbol: String, color: Color, text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: symbol)
                .font(.system(size: 11))
                .foregroundStyle(color)
                .frame(width: 14)
            Text(text)
                .font(.caption)
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("Device").font(.title2).bold().foregroundStyle(Theme.textPrimary)

                Panel(title: "Hardware") {
                    InfoGrid(rows: hardwareRows)
                }

                Panel(title: "Connection & driver") {
                    InfoGrid(rows: connectionRows)
                    Text("The 1st-gen Scarlett family is USB Audio Class 2.0 — no Focusrite kernel driver, no installer. macOS's built-in usbaudiod claims the audio + MIDI interfaces; this app talks to endpoint 0 directly for DSP control transfers, which doesn't conflict.")
                        .font(.caption).foregroundStyle(Theme.textSecondary)
                        .padding(.top, 6)
                }

                Panel(title: "Clock & sample rate") {
                    HStack(alignment: .top, spacing: 28) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Clock source").font(.subheadline).foregroundStyle(Theme.textPrimary)
                            ThemedMenuPicker(
                                options: state.profile.sources.contains { $0.displayName.hasPrefix("ADAT") }
                                    ? [ClockSource.internalClock, .spdif, .adat]
                                    : [ClockSource.internalClock, .spdif],
                                displayName: { $0.displayName },
                                selection: Binding(
                                    get: { state.clock },
                                    set: { state.userSetClock($0) }
                                ),
                                width: 160
                            )
                            .disabled(!state.isConnected)
                        }
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Sample rate").font(.subheadline).foregroundStyle(Theme.textPrimary)
                            ThemedMenuPicker(
                                options: SampleRateOption.allCases,
                                displayName: { $0.displayName },
                                selection: Binding(
                                    get: { SampleRateOption(rawValue: state.sampleRate) ?? .hz48000 },
                                    set: { state.userSetSampleRate($0.rawValue) }
                                ),
                                width: 160
                            )
                            .disabled(!state.isConnected)
                        }
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Sync status").font(.subheadline).foregroundStyle(Theme.textPrimary)
                            HStack(spacing: 6) {
                                Image(systemName: state.isConnected
                                      ? (state.syncLocked ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                                      : "questionmark.circle")
                                    .foregroundStyle(state.isConnected
                                        ? (state.syncLocked ? .green : .orange)
                                        : Theme.textSecondary)
                                Text(state.isConnected
                                     ? (state.syncLocked ? "Locked" : "No lock")
                                     : "Unknown")
                                    .foregroundStyle(Theme.textSecondary)
                            }
                            .padding(.top, 2)
                        }
                        Spacer()
                    }
                    Text("Changing the sample rate while audio is streaming will interrupt usbaudiod and may glitch playback. Also set the same rate in your DAW or system audio — if the host stays at 44.1 kHz while the Scarlett runs at 48 kHz, playback pitch will shift (~1 semitone).")
                        .font(.caption).foregroundStyle(Theme.textSecondary)
                        .padding(.top, 6)
                }

                Panel(title: "Persistence & reset") {
                    HStack(spacing: 10) {
                        FeedbackButton(action: { await state.saveToFlash() }) { phase in
                            FeedbackLabel(phase: phase, title: "Save to hardware", doneTitle: "Saved")
                        }
                            .help("Writes current state to the device's flash so it survives a power cycle. Flash has finite write cycles; don't call this every change.")
                            .disabled(!state.isConnected)
                        FeedbackButton(action: { state.userLoadFromDevice() }) { phase in
                            FeedbackLabel(phase: phase, title: "Load from device", doneTitle: "Reloaded")
                        }
                            .help("Re-read the matrix state (sources + cell gains) from the device. Useful if another tool changed the device behind the app's back, or after a power cycle. Routing isn't refreshed — the firmware doesn't report routes back.")
                            .disabled(!state.isConnected)
                        Button("Reset routing & matrix", role: .destructive) {
                            confirmReset = true
                        }
                        .help("Route Monitor and the headphone outputs to their default sources, turn every other output off, reset the matrix to its default layout (inputs seeded, levels 0, pans centered, no mutes / solos / links, default channel names) and the USB capture routes to their defaults, and turn Monitor mono off. The pinned DAW return is re-applied automatically. Hardware switches, clock, sample rate and output volumes are untouched.")
                        .disabled(!state.isConnected)
                        Spacer()
                    }
                }

                EventLogPanel(state: state)

                Panel(title: "Compatibility") {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("This build drives every shipping 1st-generation USB Scarlett, with byte tables extracted from the original MixControl. The 8i6 and 18i8 are confirmed on hardware; the rest are beta and need an owner to verify.")
                            .font(.caption)
                            .foregroundStyle(Theme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.bottom, 2)
                        VStack(alignment: .leading, spacing: 3) {
                            // Data-driven from the profile list so it can't go stale
                            // as devices are added or promoted. Confirmed (not
                            // experimental) devices first, then beta, each alphabetical.
                            let devices = DeviceProfile.all.sorted { a, b in
                                a.isExperimental != b.isExperimental
                                    ? !a.isExperimental
                                    : a.displayName < b.displayName
                            }
                            ForEach(devices, id: \.productID) { p in
                                let name = p.modelName
                                compatRow(symbol: p.isExperimental ? "circle.dashed" : "checkmark.circle.fill",
                                          color: p.isExperimental ? .orange : .green,
                                          text: p.isExperimental
                                              ? "\(name) — beta, needs hardware confirmation"
                                              : "\(name) — confirmed on hardware")
                            }
                            compatRow(symbol: "xmark.circle.fill",
                                      color: .red,
                                      text: "2nd / 3rd / 4th-gen Scarletts — different protocol, won't work")
                            compatRow(symbol: "xmark.circle.fill",
                                      color: .red,
                                      text: "Saffire / other Focusrite families — different USB layer entirely")
                        }
                    }
                }
            }
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Theme.background)
        .resetConfirmation(isPresented: $confirmReset, state: state)
    }

    private var hardwareRows: [InfoGrid.Row] {
        let profile = state.profile
        return [
            .init(label: "Model",        value: profile.modelName),
            .init(label: "Generation",   value: profile.isSupported
                  ? "1st Gen (supported)"
                  : "1st Gen — detected, not supported in this build"),
            .init(label: "Firmware",     value: state.isConnected ? state.firmware.map(String.init) ?? "—" : "—"),
            .init(label: "Serial",       value: state.isConnected ? (state.serial ?? "Not available on this unit") : "—"),
            .init(label: "Vendor",       value: "Focusrite (0x1235)"),
            .init(label: "Product",      value: String(format: "0x%04X", profile.productID)),
        ]
    }

    private var connectionRows: [InfoGrid.Row] {
        let conn: String
        if state.device == nil { conn = "Not found" }
        else if state.connectionError != nil { conn = "Error" }
        else { conn = "Connected via USB" }

        return [
            .init(label: "Status",       value: conn,
                  valueColor: state.device == nil || state.connectionError != nil ? .red : .green),
            .init(label: "Class",        value: "USB Audio Class 2.0 (vendor-extended)"),
            .init(label: "Audio path",   value: "Owned by macOS usbaudiod"),
            .init(label: "MIDI path",    value: "Owned by macOS MIDIServer"),
            .init(label: "DSP control",  value: "Endpoint 0 (this app)"),
            .init(label: "Error",        value: state.connectionError ?? "—",
                  valueColor: state.connectionError == nil ? Theme.textSecondary : .red),
        ]
    }
}

/// Event log panel for the Device tab.  Lists recent USB, sync and
/// Core Audio events from `state.deviceEvents`, newest first.
@MainActor
struct EventLogPanel: View {
    @Bindable var state: MixerState

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f
    }()

    var body: some View {
        Panel(title: "Event log") {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("USB transfers, sync changes, Core Audio device presence. Most recent first.")
                        .font(.caption)
                        .foregroundStyle(Theme.textSecondary)
                    Spacer()
                    Button("Clear") { state.clearDeviceEvents() }
                        .disabled(state.deviceEvents.isEmpty)
                }
                Divider().background(Theme.divider)
                if state.deviceEvents.isEmpty {
                    Text("No events yet.")
                        .font(.caption).foregroundStyle(Theme.textSecondary)
                        .padding(.vertical, 8)
                } else {
                    ScrollView {
                        VStack(spacing: 3) {
                            ForEach(state.deviceEvents) { event in
                                EventRow(event: event)
                            }
                        }
                    }
                    .frame(maxHeight: 220)
                }
            }
        }
    }
}

struct EventRow: View {
    let event: DeviceEvent

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: event.severity.systemImage)
                .font(.system(size: 11))
                .foregroundStyle(event.severity.color)
                .frame(width: 16)
            Text(EventLogPanel.formatTime(event.timestamp))
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(Theme.textSecondary)
                .frame(width: 70, alignment: .leading)
            Text(event.category)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Theme.textSecondary)
                .frame(width: 90, alignment: .leading)
            Text(event.message)
                .font(.system(size: 11))
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(2)
            Spacer(minLength: 0)
        }
        .padding(.vertical, 2)
        .padding(.horizontal, 4)
    }
}

extension EventLogPanel {
    static func formatTime(_ d: Date) -> String { timeFormatter.string(from: d) }
}

/// Simple label-value table for the Device pane.
struct InfoGrid: View {
    struct Row: Identifiable {
        let id = UUID()
        let label: String
        let value: String
        var valueColor: Color = Theme.textPrimary
    }
    let rows: [Row]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(rows) { row in
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(row.label)
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.textSecondary)
                        .frame(width: 110, alignment: .leading)
                    Text(row.value)
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(row.valueColor)
                        .textSelection(.enabled)
                    Spacer(minLength: 0)
                }
            }
        }
    }
}

// MARK: - Shared components

struct Panel<Content: View>: View {
    let title: String
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.subheadline.bold()).foregroundStyle(Theme.textPrimary)
            content()
        }
        .padding(16)
        .background(Theme.panel)
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }
}

extension View {
    /// Confirmation before `userResetRoutingAndMatrix()`, which throws away
    /// the current routing and mix — shared by the Device page and the
    /// Presets page's Factory default.
    func resetConfirmation(isPresented: Binding<Bool>, state: MixerState,
                           title: String = "Reset routing & matrix?",
                           confirm: String = "Reset") -> some View {
        confirmationDialog(title, isPresented: isPresented, titleVisibility: .visible) {
            Button(confirm, role: .destructive) { state.userResetRoutingAndMatrix() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Monitor and headphone outputs go back to their default sources, every other output is turned off, the matrix and USB capture routes return to their defaults, and channel names are cleared. Output volumes and hardware settings are kept.")
        }
    }
}
