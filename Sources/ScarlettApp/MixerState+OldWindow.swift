import ScarlettCore

/// What the old Routing and Device pages and the old panel call.  Goes away
/// with them.
extension MixerState {
    var connectionError: String? {
        if case .disconnected(let reason) = connection { return reason }
        return nil
    }

    var routerPickerOptions: [MixBus] { profile.routerPickerSources.map { profile.mixBus(fromWireByte: $0.byte) } }
    var routes: [UInt16: MixBus] { setup?.outputs ?? [:] }
    var captureRoutes: [Int: MixBus] { usbInputs }

    func userSetRoute(wValue: UInt16, to source: MixBus) { edit { $0.outputs[wValue] = source } }
    func userResetRoutingAndMatrix() { userLoadStandardSetup() }
}
