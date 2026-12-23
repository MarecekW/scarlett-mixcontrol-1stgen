import AppKit
import ScarlettCore

extension MixerState {
    /// How fast `peaksHeld` falls.
    private static let decayDbPerSecond = 6.0

    /// Connect, then keep the meters going while something shows them.
    func runMeters() async {
        var lastTick = Date(), lastClockRead = Date.distantPast
        var hasOldPeaks = true
        while !Task.isCancelled {
            guard let device, isConnected else {
                attemptConnect()
                if !isConnected { try? await Task.sleep(for: .seconds(2)) }
                hasOldPeaks = true
                lastTick = Date()
                continue
            }
            // The knob works only through the app, so it's read with every
            // window closed too.
            if profile.hasHardwareMonitorControls, let panel = try? device.getHardwareMonitorControls() {
                applyFrontPanel(panel)
            }
            let app = AppController.shared
            guard (!NSApp.isHidden && app.isMainWindowOnScreen) || app.isPanelOnScreen else {
                hasOldPeaks = true
                // Blank, so opening a window doesn't flash an old level.
                if peaks != .empty { (peaks, peaksHeld) = (.empty, .empty) }
                try? await Task.sleep(for: .milliseconds(profile.hasHardwareMonitorControls ? 100 : 500))
                lastTick = Date()
                continue
            }
            // The interface holds each peak until it's read.
            if hasOldPeaks { _ = try? device.readPeaks() }
            hasOldPeaks = false
            let now = Date()
            readMeters(device, decay: Self.decayDbPerSecond * now.timeIntervalSince(lastTick))
            lastTick = now
            guard isConnected else {
                try? await Task.sleep(for: .seconds(2))
                continue
            }
            if now.timeIntervalSince(lastClockRead) >= 1 {
                lastClockRead = now
                readClock()
            }
            // 12 Hz: each read is three USB transfers, and most of the app's
            // idle CPU.
            try? await Task.sleep(for: .milliseconds(83))
        }
    }

    private func readMeters(_ device: ScarlettDevice, decay: Double) {
        do {
            let reading = try device.readPeaks()
            peaks = reading
            peaksHeld = reading.combined(with: peaksHeld) { new, old in max(new, old - decay) }
            peaksMax = reading.combined(with: peaksMax, using: max)
            if metersStale { logEvent(.info, "USB", "Meters are back") }
            metersStale = false
        } catch {
            if !metersStale { logEvent(.warning, "USB", "Reading the meters failed: \(error)") }
            metersStale = true
            if Self.isDisconnectError(error) {
                disconnect(.disconnected("\(error)"), "Device disconnected during a transfer", severity: .error)
            }
        }
    }

    func clearMaxPeaks() { peaksMax = .empty }
    func clearMaxPeak(_ source: MixBus) { peaksMax.clear(source, profile: profile) }
}

private extension PeakReading {
    /// Each level joined with the one in the same place of `other`; alone
    /// where `other` has none (its size differs between models).
    func combined(with other: PeakReading, using join: (Double, Double) -> Double) -> PeakReading {
        func joined(_ a: [Double], _ b: [Double]) -> [Double] {
            a.indices.map { b.indices.contains($0) ? join(a[$0], b[$0]) : a[$0] }
        }
        return PeakReading(inputs: joined(inputs, other.inputs), daw: joined(daw, other.daw),
                           mixer: joined(mixer, other.mixer))
    }

    mutating func clear(_ source: MixBus, profile: DeviceProfile) {
        let byte = profile.wireByte(for: source)
        if let i = profile.dawMeterIndex(forByte: byte), daw.indices.contains(i) {
            daw[i] = -.infinity
        } else if let i = profile.inputMeterIndex(forByte: byte), inputs.indices.contains(i) {
            inputs[i] = -.infinity
        } else if let i = profile.mixMeterIndex(forByte: byte), mixer.indices.contains(i) {
            mixer[i] = -.infinity
        }
    }
}
