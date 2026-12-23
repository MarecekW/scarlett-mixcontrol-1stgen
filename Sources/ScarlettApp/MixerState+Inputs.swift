import ScarlettCore

extension MixerState {
    // MARK: - Switches (analog inputs are 1-based)

    func userSetImpedance(channel: Int, mode: Impedance) {
        guard profile.impedanceChannels.contains(channel) else { return }
        if mode == .instrument { instrumentInputs.insert(channel) } else { instrumentInputs.remove(channel) }
        sync?.perform { try $0.setImpedance(channel: channel - 1, mode: mode) }
    }

    func userSetHiLo(channel: Int, hi: Bool) {
        guard profile.hiLoChannels.contains(channel) else { return }
        if hi { highGainInputs.insert(channel) } else { highGainInputs.remove(channel) }
        sync?.perform { try $0.setHiLoGain(channel: channel, hi: hi) }
    }

    func userSetPad(channel: Int, on: Bool) {
        guard profile.padChannels.contains(channel) else { return }
        if on { paddedInputs.insert(channel) } else { paddedInputs.remove(channel) }
        sync?.perform { try $0.setPad(channel: channel - 1, on: on) }
    }

    // MARK: - USB inputs (0-based)

    /// Whether the Mac records something else than at first.
    func isUSBInputChanged(_ input: Int) -> Bool {
        usbInputs[input].map { $0 != profile.defaultCaptureSources[input] } ?? false
    }

    /// Choose what the Mac records on a USB input.
    func userSetCaptureRoute(channel: Int, to source: MixBus) { setUSBInputs([channel: source]) }

    /// Focusrite's default sources.
    func resetUSBInputs() {
        setUSBInputs(Dictionary(uniqueKeysWithValues:
            profile.defaultCaptureSources.enumerated().map { ($0.offset, $0.element) }))
    }

    private func setUSBInputs(_ inputs: [Int: MixBus]) { asOneStep { applyUSBInputs(inputs) } }

    /// Without an undo step.
    func applyUSBInputs(_ inputs: [Int: MixBus]) {
        let inputs = inputs.filter { (0..<profile.usbInputCount).contains($0.key) }
        usbInputs.merge(inputs) { $1 }
        store.save(usbInputs: usbInputs, for: profile)
        var image: DeviceImage = [:]
        for (input, source) in inputs {
            image[.usbInput(input)] = profile.supportedWireByte(for: source).map { [$0, 0] }
        }
        sync?.setAndResend(image)
    }

    // MARK: - Clock

    func userSetClock(_ source: ClockSource) {
        clock = source
        sync?.perform { try $0.setClockSource(source) }
    }

    static let sampleRates: [UInt32] = [44100, 48000, 88200, 96000]
    static func title(ofSampleRate hz: UInt32) -> String {
        (Double(hz) / 1000).formatted(.number.precision(.fractionLength(0...1))) + " kHz"
    }

    /// Through macOS, so it plays at the right speed.  Straight to the
    /// interface if macOS won't.
    func userSetSampleRate(_ hz: UInt32) {
        guard let device, device.writesAllowed else { return }
        sampleRate = hz
        if AudioDevice.named(profile.modelName)?.setSampleRate(hz) != true {
            sync?.perform { try $0.setSampleRate(hz) }
        }
    }
}
