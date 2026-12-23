import Foundation

/// Keeps the interface holding what the app wants: remembers what was sent
/// and sends only the differences, one control at a time, always from the
/// newest target.  Fast changes to one control merge by themselves.
///
/// The order protects ears: levels go down first, then sources and routing
/// change, then levels go up.
public final class DeviceSync: @unchecked Sendable {
    private let device: ScarlettDevice
    private let queue = DispatchQueue(label: "scarlett.usb", qos: .userInitiated)
    private let retryDelay: TimeInterval
    private let onFailure: @Sendable (Error) -> Void

    // Guarded by `lock`.
    private let lock = NSLock()
    private var target: DeviceImage = [:]
    private var sent: DeviceImage = [:]
    private var isStopped = false

    // Only used on `queue`.
    private var failures = 0
    private static let maxRetries = 3

    /// `onFailure` runs on the USB queue, once, after the last retry.
    public init(device: ScarlettDevice, retryDelay: TimeInterval = 1,
                onFailure: @escaping @Sendable (Error) -> Void = { _ in }) {
        self.device = device
        self.retryDelay = retryDelay
        self.onFailure = onFailure
    }

    /// Set what these controls should hold; others keep their target.
    public func set(_ image: DeviceImage) {
        lock.withLock { target.merge(image) { $1 } }
        queue.async { self.failures = 0; self.sendDifferences() }
    }

    /// Set these controls and send them even if nothing seems to have
    /// changed, in case other software changed the interface.
    public func setAndResend(_ image: DeviceImage) {
        lock.withLock { target.merge(image) { $1 } }
        queue.async {
            self.lock.withLock { for control in image.keys { self.sent[control] = nil } }
            self.readSources()
            self.failures = 0
            self.sendDifferences()
        }
    }

    /// Take these bytes, just read from the interface, as what it holds and
    /// should hold.
    public func adopt(_ image: DeviceImage) {
        lock.withLock {
            target.merge(image) { $1 }
            sent.merge(image) { $1 }
        }
    }

    /// The bytes last sent (or adopted) for a control.
    public func lastSent(_ control: DeviceControl) -> [UInt8]? { lock.withLock { sent[control] } }

    /// Run a transfer after everything set so far has been sent.
    public func perform(_ work: @escaping @Sendable (ScarlettDevice) -> Void) {
        queue.async { work(self.device) }
    }

    /// Wait until everything set so far has been sent.
    public func waitUntilSent() { queue.sync {} }

    /// The interface is gone: drop what hasn't been sent.
    public func stop() { lock.withLock { isStopped = true } }

    // MARK: - Sending (on `queue`)

    /// Sources can be read on every model, so what the interface has decides
    /// whether a channel needs to be silenced first.
    private func readSources() {
        let sources = lock.withLock { target.keys.filter { if case .source = $0 { true } else { false } } }
        for control in sources {
            guard let bytes = try? device.read(control) else { continue }
            lock.withLock { if sent[control] == nil { sent[control] = bytes } }
        }
    }

    private func sendDifferences() {
        while let (control, bytes) = lock.withLock({
            isStopped ? nil : Self.nextWrite(from: sent, to: target)
        }) {
            do {
                try device.write(control, bytes)
                lock.withLock { sent[control] = bytes }
                failures = 0
            } catch ScarlettError.writesBlocked {
                return
            } catch {
                retry(after: error)
                return
            }
        }
    }

    private func retry(after error: Error) {
        failures += 1
        guard failures <= Self.maxRetries else { return onFailure(error) }
        queue.asyncAfter(deadline: .now() + retryDelay) { self.sendDifferences() }
    }

    /// The next control to write, or nil when nothing differs.
    static func nextWrite(from sent: DeviceImage, to target: DeviceImage) -> (DeviceControl, [UInt8])? {
        let pending = target.filter { sent[$0.key] != $0.value }
        guard !pending.isEmpty else { return nil }

        // Sources about to change, by channel, and the bytes they'll hold.
        var sources: [Int: [UInt8]] = [:]
        for case (.source(let channel), let bytes) in pending { sources[channel] = bytes }

        var best: (rank: Int, control: DeviceControl, bytes: [UInt8])?
        func consider(_ rank: Int, _ control: DeviceControl, _ bytes: [UInt8]) {
            if best == nil || rank < best!.rank { best = (rank, control, bytes) }
        }

        for (control, bytes) in pending {
            switch control {
            case .gain(let channel, _) where sent[control] == nil && sources[channel] != nil:
                // Unknown level on a channel that gets a new source: silence it.
                consider(1, control, gainBytes(db: MixGain.floorDb))
            case .gain, .outputLevel, .outputMute:
                let new = control.loudness(bytes)!
                guard let old = sent[control].flatMap(control.loudness) else {
                    consider(4, control, bytes)   // not known: before routing opens anything
                    continue
                }
                consider(new < old ? 0 : 6, control, bytes)
            case .source(let channel):
                // The interface plays a source twice if two channels hold it,
                // so take it off the old channel first.
                let holder = bytes[0] == 0xff ? nil : sources.keys.first {
                    $0 != channel && sent[.source(channel: $0)]?[0] == bytes[0]
                }
                if let holder {
                    consider(2, .source(channel: holder), [0xff, 0])
                } else {
                    consider(3, control, bytes)
                }
            case .output, .usbInput:
                consider(5, control, bytes)
            }
        }
        return best.map { ($0.control, $0.bytes) }
    }
}
