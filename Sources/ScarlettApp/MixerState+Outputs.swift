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
    var visibleOutputGroups: [OutputPair] { physicalOutputGroups.filter { visiblePairLabels.contains($0.label) } }
    /// Pairs with a volume; digital outputs have none.
    var menuBarEligibleGroups: [OutputPair] {
        physicalOutputGroups.filter { $0.outputs.contains { profile.hasGainStage(wValue: $0.wValue) } }
    }
    var menuBarOutputGroups: [OutputPair] { menuBarEligibleGroups.filter { menuBarPairLabels.contains($0.label) } }
    /// Left side of the Monitor pair, the one Dim works on.
    var monitorPairLeftWValue: UInt16 { physicalOutputGroups.first?.outputs.first?.wValue ?? 0 }

    // MARK: - Levels

    func pairAtten(leftWValue: UInt16) -> Double { pairAttens[leftWValue] ?? 0 }
    func outputMuted(_ output: UInt16) -> Bool { outputMutes[output] ?? false }

    func userSetPairAtten(leftWValue: UInt16, db: Double) {
        guard profile.hasGainStage(wValue: leftWValue) else { return }
        pairAttens[leftWValue] = db
        if dimEnabled, leftWValue == monitorPairLeftWValue { store.save(dimmedLevel: db, for: profile) }
        sendLevel(ofPair: leftWValue)
    }

    /// Lower Monitor for a moment; its fader keeps its place.
    func userToggleDim() {
        dimEnabled.toggle()
        store.save(dimmedLevel: dimEnabled ? pairAtten(leftWValue: monitorPairLeftWValue) : nil, for: profile)
        sendLevel(ofPair: monitorPairLeftWValue)
    }

    func userSetOutputMute(wValue: UInt16, muted: Bool) {
        guard profile.hasGainStage(wValue: wValue) else { return }
        outputMutes[wValue] = muted
        sync?.set([.outputMute(wValue): muteBytes(muted)])
    }

    func userSetMasterMute(_ muted: Bool) {
        masterMuted = muted
        sync?.perform { try $0.setMute(.master, muted: muted) }
    }

    private func sendLevel(ofPair left: UInt16) {
        let isMonitor = left == monitorPairLeftWValue
        var db = pairAtten(leftWValue: left)
        if isMonitor, dimEnabled { db = max(MixGain.floorDb, db - Self.dimDb) }
        let outputs = physicalOutputGroups.first { $0.outputs.first?.wValue == left }?.outputs ?? []
        sync?.set(Dictionary(uniqueKeysWithValues: outputs.map { (.outputLevel($0.wValue), attenuationBytes(db: db)) }))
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
            let levels = group.outputs.compactMap { image[.outputLevel($0.wValue)].map(attenuationDb) }
            guard let left = group.outputs.first?.wValue, !levels.isEmpty else { continue }
            pairAttens[left] = levels.reduce(0, +) / Double(levels.count)
        }

        // Dim is still on only if the interface has exactly the dimmed level.
        // Otherwise turning it off would jump to a level from another time.
        let monitor = monitorPairLeftWValue
        dimEnabled = false
        if let level = store.dimmedLevel(for: profile) {
            if image[.outputLevel(monitor)] == attenuationBytes(db: max(MixGain.floorDb, level - Self.dimDb)) {
                dimEnabled = true
                pairAttens[monitor] = level
            } else {
                store.save(dimmedLevel: nil, for: profile)
            }
        }
    }

    // MARK: - 18i20 front panel

    /// The 18i20 only reports its knob and its Dim and Mute buttons; the app
    /// has to apply them.  When connecting, only if that is quieter: a knob
    /// that never did anything may be all the way up.
    func applyFrontPanel(_ panel: HardwareMonitorState) {
        let monitor = monitorPairLeftWValue
        let level = panel.monitorDb(dimDb: Self.dimDb)
        let isFirst = hwMonitor == nil
        guard panel != hwMonitor else { return }
        if let old = hwMonitor {
            if old.dim != panel.dim { logEvent(.info, "Monitor", "Front panel Dim \(panel.dim ? "on" : "off")") }
            if old.mute != panel.mute { logEvent(.info, "Monitor", "Front panel Mute \(panel.mute ? "on" : "off")") }
        }
        hwMonitor = panel
        guard frontPanelControlsMonitor, !isFirst || level < pairAtten(leftWValue: monitor) else { return }
        userSetPairAtten(leftWValue: monitor, db: level)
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
