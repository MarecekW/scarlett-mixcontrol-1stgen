import ScarlettCore

extension MixerState {
    typealias OutputPair = (label: String, outputs: [PhysicalOutput])

    /// What Dim takes off, as on Focusrite's own mixer.
    static let dimDb = 18.0

    /// Output pairs in the model's order.
    var physicalOutputGroups: [OutputPair] {
        var groups: [OutputPair] = []
        for output in profile.physicalOutputs {
            if let index = groups.firstIndex(where: { $0.label == output.pairLabel }) {
                groups[index].outputs.append(output)
            } else {
                groups.append((output.pairLabel, [output]))
            }
        }
        return groups
    }
    /// "Out 1+2", as macOS and the back panel count them.
    static func number(of pair: OutputPair) -> String {
        "Out " + pair.outputs.map { "\($0.wValue + 1)" }.joined(separator: "+")
    }
    var visibleOutputGroups: [OutputPair] { physicalOutputGroups.filter { visiblePairLabels.contains($0.label) } }
    /// Pairs with a volume; digital outputs have none.
    var menuBarEligibleGroups: [OutputPair] {
        physicalOutputGroups.filter { $0.outputs.contains { profile.hasGainStage(wValue: $0.wValue) } }
    }
    var menuBarOutputGroups: [OutputPair] { menuBarEligibleGroups.filter { menuBarPairLabels.contains($0.label) } }
    /// Left side of the Monitor pair, the one Dim works on.
    var monitorPairLeftWValue: UInt16 { physicalOutputGroups.first?.outputs.first?.wValue ?? 0 }

    // MARK: - Levels

    /// For display; 0 while it isn't known.
    func pairAtten(leftWValue: UInt16) -> Double { pairAttens[leftWValue] ?? 0 }
    func outputMuted(_ output: UInt16) -> Bool { outputMutes[output] ?? false }
    /// Both sides are.
    func isMuted(_ pair: OutputPair) -> Bool { pair.outputs.allSatisfy { outputMuted($0.wValue) } }
    /// "L" or "R" if only that side is.
    func mutedSide(of pair: OutputPair) -> String? {
        isMuted(pair) ? nil : pair.outputs.first { outputMuted($0.wValue) }?.side
    }
    /// It plays a stereo mix that's switched to mono.
    func isMono(_ pair: OutputPair) -> Bool {
        guard case .stereoMix(let mixPair) = routeChoice(ofPair: pair) else { return false }
        return monoMixPairs.contains(mixPair)
    }
    func isMonitor(_ pair: OutputPair) -> Bool { pair.outputs.first?.wValue == monitorPairLeftWValue }
    /// Muted by something other than its own buttons.
    func isMutedElsewhere(_ pair: OutputPair) -> Bool { masterMuted || (isMonitor(pair) && frontPanelMutes) }
    /// Dimmed with either button.
    var isMonitorDimmed: Bool { dimEnabled || frontPanelDims }

    func userSetPairAtten(leftWValue: UInt16, db: Double) {
        asOneStep { applyPairAtten(leftWValue: leftWValue, db: db) }
    }

    /// Without an undo step.
    func applyPairAtten(leftWValue: UInt16, db: Double) {
        guard profile.hasGainStage(wValue: leftWValue) else { return }
        pairAttens[leftWValue] = db
        sendLevel(ofPair: leftWValue)
    }

    /// Lower Monitor for a moment; its fader keeps its place.
    func userToggleDim() {
        guard pairAttens[monitorPairLeftWValue] != nil else { return }
        dimEnabled.toggle()
        sendLevel(ofPair: monitorPairLeftWValue)
    }

    func userSetOutputMute(wValue: UInt16, muted: Bool) {
        guard profile.hasGainStage(wValue: wValue) else { return }
        outputMutes[wValue] = muted
        sync?.set([.outputMute(wValue): muteBytes(muted)])
    }

    /// Both sides together.
    func toggleMute(_ pair: OutputPair) {
        let isMuted = isMuted(pair)
        for output in pair.outputs { userSetOutputMute(wValue: output.wValue, muted: !isMuted) }
    }

    func userSetMasterMute(_ muted: Bool) {
        masterMuted = muted
        sync?.perform { try $0.setMute(.master, muted: muted) }
    }

    /// What a pair's fader comes out as; nil if it isn't known.
    private func effectiveLevel(ofPair left: UInt16) -> Double? {
        guard let level = pairAttens[left], left == monitorPairLeftWValue else { return pairAttens[left] }
        if frontPanelMutes { return MixGain.floorDb }
        return isMonitorDimmed ? max(MixGain.floorDb, level - Self.dimDb) : level
    }

    func sendLevel(ofPair left: UInt16) {
        guard isConnected, let group = physicalOutputGroups.first(where: { $0.outputs.first?.wValue == left }),
              let level = effectiveLevel(ofPair: left) else { return }
        sync?.set(Dictionary(uniqueKeysWithValues: group.outputs.map {
            (.outputLevel($0.wValue), attenuationBytes(db: level))
        }))
        if left == monitorPairLeftWValue {
            store.save(MonitorLevel(fader: pairAtten(leftWValue: left), isDimmed: dimEnabled, sent: level), for: profile)
        }
    }

    /// Take the levels and mutes the interface has.  They're never sent when
    /// connecting.
    func readOutputs() {
        guard let device else { return }
        if let muted = try? device.getMute(.master) { masterMuted = muted }
        var image: DeviceImage = [:]
        let outputs = profile.physicalOutputs.map(\.wValue).filter(profile.hasGainStage)
        sync?.adopt { device in
            for control in outputs.flatMap({ [DeviceControl.outputLevel($0), .outputMute($0)] }) {
                image[control] = try? device.read(control)
            }
            return image
        }
        for output in outputs {
            if let mute = image[.outputMute(output)] { outputMutes[output] = mute[0] != 0 }
        }
        for group in menuBarEligibleGroups {
            let levels = group.outputs.compactMap { image[.outputLevel($0.wValue)].map(levelDb) }
            guard let left = group.outputs.first?.wValue, levels.count == group.outputs.count else { continue }
            pairAttens[left] = levels.reduce(0, +) / Double(levels.count)
        }

        // The fader and Dim are as saved only if the interface has exactly
        // what they came out as.  Otherwise turning Dim off would jump to a
        // level from another time.
        let monitor = monitorPairLeftWValue
        dimEnabled = false
        if let saved = store.monitorLevel(for: profile),
           physicalOutputGroups[0].outputs.allSatisfy({
               image[.outputLevel($0.wValue)] == attenuationBytes(db: saved.sent)
           }) {
            pairAttens[monitor] = saved.fader
            dimEnabled = saved.isDimmed
        }
    }

    // MARK: - Routing and meters

    func routeChoice(ofPair pair: OutputPair) -> RouteChoice {
        setup?.routeChoice(left: setup?.outputs[pair.outputs[0].wValue],
                           right: setup?.outputs[pair.outputs[1].wValue]) ?? .split(left: nil, right: nil)
    }

    func setRoute(_ choice: RouteChoice, ofPair pair: OutputPair) {
        edit {
            $0.outputs[pair.outputs[0].wValue] = choice.sides.left
            $0.outputs[pair.outputs[1].wValue] = choice.sides.right
        }
    }

    /// What an output plays in dB, worked out: the interface reports only the
    /// level before its fader, Dim and mutes.
    func outputLevel(_ output: UInt16, in reading: PeakReading) -> Double {
        guard !masterMuted, !outputMuted(output) else { return -.infinity }
        let level = sourceLevel(ofOutput: output, in: reading)
        guard profile.hasGainStage(wValue: output) else { return level }
        let left = physicalOutputGroups.first { $0.outputs.contains { $0.wValue == output } }?.outputs[0].wValue
        let gain = left.flatMap(effectiveLevel) ?? 0
        return gain > MixGain.floorDb ? level + gain : -.infinity
    }

    /// The same before the fader, where a mix clips.
    func sourceLevel(ofOutput output: UInt16, in reading: PeakReading) -> Double {
        setup?.outputs[output].map { reading.level(for: $0, profile: profile) } ?? -.infinity
    }

    /// Everything that plays or records a mix on any side, except one output
    /// pair.
    func listeners(toMix mix: Int, except pair: OutputPair? = nil) -> [String] {
        guard let setup else { return [] }
        func plays(_ source: MixBus?) -> Bool { source?.matrixIndex.map(setup.mix) == setup.mix(of: mix) }
        let outputs = physicalOutputGroups.filter { group in
            group.label != pair?.label && group.outputs.contains { plays(setup.outputs[$0.wValue]) }
        }
        return outputs.map(\.label) + usbInputs.filter { plays($0.value) }.keys.sorted().map { "DAW input \($0 + 1)" }
    }

    // MARK: - 18i20 front panel

    var frontPanelDims: Bool { frontPanelControlsMonitor && hwMonitor?.dim == true }

    var frontPanelMutes: Bool { frontPanelControlsMonitor && hwMonitor?.mute == true }

    /// The 18i20 only reports its knob and its Dim and Mute buttons; the app
    /// has to apply them.  The knob picks up the fader as on other mixers:
    /// it moves it once it's at or below it, so it never makes a sudden jump
    /// up.  One that never did anything may be all the way up.
    func applyFrontPanel(_ panel: HardwareMonitorState) {
        let old = hwMonitor
        guard panel != old else { return }
        hwMonitor = panel
        if let old, old.dim != panel.dim { logEvent(.info, "Monitor", "Front panel Dim \(panel.dim ? "on" : "off")") }
        if let old, old.mute != panel.mute { logEvent(.info, "Monitor", "Front panel Mute \(panel.mute ? "on" : "off")") }
        guard frontPanelControlsMonitor else { return }

        let monitor = monitorPairLeftWValue, knob = panel.potAttenuationDb
        guard let fader = pairAttens[monitor] else { return }
        if knob <= fader || old?.potAttenuationDb == fader {
            pairAttens[monitor] = knob
            history.amendStart { $0.outputLevels[monitor] = knob }
        }
        sendLevel(ofPair: monitor)
    }

    // MARK: - Which pairs are shown

    func userToggleOutputPairVisible(label: String) {
        visiblePairLabels.formSymmetricDifference([label])
        store.save(visibleOutputs: visiblePairLabels, for: profile)
    }

    func userToggleMenuBarOutput(label: String) {
        menuBarPairLabels.formSymmetricDifference([label])
        store.save(menuBarOutputs: menuBarPairLabels, for: profile)
    }
}
