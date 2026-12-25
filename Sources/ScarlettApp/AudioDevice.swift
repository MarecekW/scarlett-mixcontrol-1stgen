import AudioToolbox
import CoreAudio
import Foundation

/// The Scarlett as macOS sees it: a Core Audio device.
struct AudioDevice {
    let id: AudioDeviceID

    /// The device whose name has this in it, e.g. "Scarlett 18i8".
    static func named(_ name: String) -> AudioDevice? {
        ids.map(AudioDevice.init).first { $0.name?.contains(name) == true }
    }

    /// Where the Mac plays sound.
    static var defaultOutput: AudioDevice? {
        var address = address(kAudioHardwarePropertyDefaultOutputDevice)
        var id = AudioDeviceID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &id) == noErr,
              id != kAudioObjectUnknown else { return nil }
        return AudioDevice(id: id)
    }

    /// A device of its own, not one that macOS made up of several.
    var isUSB: Bool {
        var address = Self.address(kAudioDevicePropertyTransportType)
        var transport: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(id, &address, 0, nil, &size, &transport) == noErr
            && transport == kAudioDeviceTransportTypeUSB
    }

    /// macOS can change its volume.
    var hasVolume: Bool {
        var address = Self.address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
                                   scope: kAudioDevicePropertyScopeOutput)
        return AudioObjectHasProperty(id, &address)
    }

    /// How many channels the Mac can record from it.
    var inputChannelCount: Int? {
        var address = Self.address(kAudioDevicePropertyStreamConfiguration, scope: kAudioDevicePropertyScopeInput)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(id, &address, 0, nil, &size) == noErr, size > 0 else { return nil }
        let buffer = UnsafeMutableRawPointer.allocate(byteCount: Int(size),
                                                      alignment: MemoryLayout<AudioBufferList>.alignment)
        defer { buffer.deallocate() }
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, buffer) == noErr else { return nil }
        let list = UnsafeMutableAudioBufferListPointer(buffer.assumingMemoryBound(to: AudioBufferList.self))
        return list.reduce(0) { $0 + Int($1.mNumberChannels) }
    }

    /// Change the rate for macOS and the interface together.
    func setSampleRate(_ hz: UInt32) -> Bool {
        var address = Self.address(kAudioDevicePropertyNominalSampleRate)
        var rate = Float64(hz)
        return AudioObjectSetPropertyData(id, &address, 0, nil,
                                          UInt32(MemoryLayout<Float64>.size), &rate) == noErr
    }

    /// Runs `changed` on the main queue whenever a device appears or goes.
    static func onDeviceListChange(_ changed: @escaping @MainActor () -> Void) {
        onChange(of: kAudioHardwarePropertyDevices, changed)
    }

    /// The same when the Mac plays sound somewhere else.
    static func onDefaultOutputChange(_ changed: @escaping @MainActor () -> Void) {
        onChange(of: kAudioHardwarePropertyDefaultOutputDevice, changed)
    }

    private static func onChange(of selector: AudioObjectPropertySelector, _ changed: @escaping @MainActor () -> Void) {
        var address = address(selector)
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main) { _, _ in
            Task { @MainActor in changed() }
        }
    }

    private static func address(_ selector: AudioObjectPropertySelector,
                                scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal)
        -> AudioObjectPropertyAddress {
        .init(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    private static var ids: [AudioDeviceID] {
        var address = address(kAudioHardwarePropertyDevices)
        let system = AudioObjectID(kAudioObjectSystemObject)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr else { return [] }
        var ids = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &ids) == noErr else { return [] }
        return ids
    }

    var name: String? {
        var address = Self.address(kAudioObjectPropertyName)
        var name: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard withUnsafeMutablePointer(to: &name, {
            AudioObjectGetPropertyData(id, &address, 0, nil, &size, $0)
        }) == noErr else { return nil }
        return name?.takeRetainedValue() as String?
    }
}
