import AppKit
import ScarlettCore

extension MixerState {
    /// Connect, then keep the meters going while something shows them.
    func runMeters() async {
        var lastClockRead = Date.distantPast
        var hasOldPeaks = true
        while !Task.isCancelled {
            guard let device, isConnected else {
                attemptConnect()
                if !isConnected { try? await Task.sleep(for: .seconds(2)) }
                hasOldPeaks = true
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
                if peaks != .empty { blankMeters() }
                try? await Task.sleep(for: .milliseconds(profile.hasHardwareMonitorControls ? 100 : 500))
                continue
            }
            let started = ContinuousClock.now
            // The interface holds each peak until it's read.
            if hasOldPeaks { _ = try? device.readPeaks() }
            hasOldPeaks = false
            readMeters(device)
            guard isConnected else {
                try? await Task.sleep(for: .seconds(2))
                continue
            }
            let now = Date()
            if now.timeIntervalSince(lastClockRead) >= 1 {
                lastClockRead = now
                readClock()
            }
            // 30 readings a second, so a drum shows when it's heard.
            // After a slow one, the window still gets some time.
            try? await Task.sleep(until: max(started + .milliseconds(33), .now + .milliseconds(10)), tolerance: .milliseconds(1))
        }
    }

    private func readMeters(_ device: ScarlettDevice) {
        do {
            let reading = try device.readPeaks()
            show(reading)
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

    /// Put a reading on the meters and hold its peaks.  Those of the outputs
    /// are held as they were played: moving a fader later doesn't move them.
    func show(_ reading: PeakReading) {
        let highest = reading.combined(with: peaksMax, using: max)
        if highest != peaksMax { peaksMax = highest }
        for output in profile.physicalOutputs {
            let level = outputLevel(output.wValue, in: reading)
            if level > outputPeak(output.wValue) { outputPeaks[output.wValue] = level }
            if sourceLevel(ofOutput: output.wValue, in: reading) >= LevelText.clip { clippedOutputs.insert(output.wValue) }
        }
        peaks = reading
        meters.allObjects.forEach { $0.refresh() }
    }

    func blankMeters() {
        peaks = .empty
        meters.allObjects.forEach { $0.blank() }
    }

    func outputPeak(_ output: UInt16) -> Double { outputPeaks[output] ?? -.infinity }

    func clearMaxPeaks() { (peaksMax, outputPeaks, clippedOutputs) = (.empty, [:], []) }
    func clearMaxPeak(_ source: MixBus) { peaksMax.clear(source, profile: profile) }
    func clearOutputPeak(_ output: UInt16) {
        outputPeaks[output] = nil
        clippedOutputs.remove(output)
    }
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
