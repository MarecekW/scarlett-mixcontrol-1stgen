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
    /// What the interface holds as far as known.  Missing: not known.
    private var sent: DeviceImage = [:]
    /// To be sent even though `sent` says it's there.
    private var stale: Set<DeviceControl> = []
    private var isStopped = false

    // Only used on `queue`.
    private var failures: [DeviceControl: Int] = [:]
    private var isRetryScheduled = false
    private static let maxRetries = 3

    /// `onFailure` runs on the USB queue: once for a control that still fails
    /// after its retries, until it works again, and for failed `perform`s.
    public init(device: ScarlettDevice, retryDelay: TimeInterval = 1,
                onFailure: @escaping @Sendable (Error) -> Void = { _ in }) {
        self.device = device
        self.retryDelay = retryDelay
        self.onFailure = onFailure
    }

    /// Set what these controls should hold; others keep their target.
    public func set(_ image: DeviceImage) {
        lock.withLock { target.merge(image) { $1 } }
        queue.async { if !self.isRetryScheduled { self.sendDifferences() } }
    }

    /// Set these controls and send them even if nothing seems to have
    /// changed, in case other software changed the interface.
    public func setAndResend(_ image: DeviceImage) {
        lock.withLock { target.merge(image) { $1 } }
        queue.async {
            self.lock.withLock {
                for control in image.keys {
                    // Sources can be read back, so those that match stay.
                    if control.isSource { self.sent[control] = nil } else { self.stale.insert(control) }
                }
            }
            if !self.isRetryScheduled { self.sendDifferences() }
        }
    }

    /// Take the bytes `read` gets from the interface as what it holds and
    /// should hold.  Nothing is sent meanwhile, and a control that is set
    /// meanwhile keeps its new target.
    public func adopt(_ read: (ScarlettDevice) -> DeviceImage) {
        queue.sync {
            let before = lock.withLock { target }
            let image = read(device)
            lock.withLock {
                sent.merge(image) { $1 }
                stale.subtract(image.keys)
                for (control, bytes) in image where target[control] == before[control] { target[control] = bytes }
            }
        }
    }

    /// What the interface holds, as last sent or adopted.
    public var lastSent: DeviceImage { lock.withLock { sent } }

    /// Run a transfer after what was set so far.
    public func perform(_ work: @escaping @Sendable (ScarlettDevice) throws -> Void) {
        queue.async {
            guard !self.lock.withLock({ self.isStopped }) else { return }
            self.sendDifferences()
            do { try work(self.device) } catch ScarlettError.writesBlocked {} catch { self.onFailure(error) }
        }
    }

    /// Run a transfer that needs the interface to hold everything set so far.
    /// Throws, without running it, if something couldn't be sent.
    public func performWhenSent<T: Sendable>(_ work: @escaping @Sendable (ScarlettDevice) throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<T, Error>) in
            queue.async {
                self.sendDifferences()
                done.resume(with: Result {
                    guard self.device.writesAllowed else { throw ScarlettError.writesBlocked }
                    guard self.lock.withLock({ !self.isStopped && self.pending.isEmpty }) else {
                        throw ScarlettError.changesNotSent
                    }
                    return try work(self.device)
                })
            }
        }
    }

    /// Wait until everything set so far has been tried, but not for retries.
    public func waitUntilSent(timeout: TimeInterval = 2) {
        let done = DispatchSemaphore(value: 0)
        queue.async {
            self.sendDifferences()
            done.signal()
        }
        _ = done.wait(timeout: .now() + timeout)
    }

    /// The interface is gone: drop what hasn't been sent.
    public func stop() { lock.withLock { isStopped = true } }

    // MARK: - Sending (on `queue`)

    /// Call with `lock` held.
    private var pending: DeviceImage {
        target.filter { sent[$0.key] != $0.value || stale.contains($0.key) }
    }

    private func sendDifferences() {
        readUnknownSources()
        // Controls that keep failing don't hold up the others.
        var skipped: Set<DeviceControl> = []
        while let (control, bytes) = lock.withLock({
            isStopped ? nil : Self.nextWrite(pending, sent: sent, stale: stale, skipping: skipped)
        }) {
            do {
                try device.write(control, bytes)
                lock.withLock {
                    sent[control] = bytes
                    stale.remove(control)
                }
                failures[control] = nil
            } catch ScarlettError.writesBlocked {
                return
            } catch {
                // It may have arrived all the same.  A source can be read
                // back; if not, it's taken to be the old one, so that no
                // other channel gets that.
                let held = control.isSource ? (try? device.read(control)) ?? lastSent[control] : nil
                lock.withLock {
                    sent[control] = held
                    stale.insert(control)
                }
                failures[control, default: 0] += 1
                if failures[control]! <= Self.maxRetries { return scheduleRetry() }
                if failures[control]! == Self.maxRetries + 1 { onFailure(error) }
                skipped.insert(control)
            }
        }
    }

    private func scheduleRetry() {
        guard !isRetryScheduled else { return }
        isRetryScheduled = true
        queue.asyncAfter(deadline: .now() + retryDelay) {
            self.isRetryScheduled = false
            self.sendDifferences()
        }
    }

    /// Sources can be read on every model, so what the interface has decides
    /// whether a channel needs to be silenced first.
    private func readUnknownSources() {
        let unknown = lock.withLock { isStopped ? [] : target.keys.filter { $0.isSource && sent[$0] == nil } }
        for control in unknown {
            guard let bytes = try? device.read(control) else { continue }
            lock.withLock { sent[control] = bytes }
        }
    }

    /// The next of the pending controls to write, or nil when none is left.
    static func nextWrite(_ pending: DeviceImage, sent: DeviceImage, stale: Set<DeviceControl>,
                          skipping skipped: Set<DeviceControl>) -> (DeviceControl, [UInt8])? {
        // Sources about to change, by channel, and the bytes they'll hold.
        var sources: [Int: [UInt8]] = [:]
        for case (.source(let channel), let bytes) in pending { sources[channel] = bytes }

        var best: (rank: Int, control: DeviceControl, bytes: [UInt8])?
        func consider(_ rank: Int, _ control: DeviceControl, _ bytes: [UInt8]) {
            guard !skipped.contains(control) else { return }
            if best == nil || rank < best!.rank { best = (rank, control, bytes) }
        }

        for (control, bytes) in pending {
            switch control {
            case .gain(let channel, _)
                where (sent[control] == nil || stale.contains(control)) && sources[channel] != nil:
                // Uncertain level on a channel that gets a new source: silence it.
                consider(1, control, gainBytes(db: MixGain.floorDb))
            case .gain, .outputLevel, .outputMute:
                let new = control.loudness(bytes)!
                guard let old = sent[control].flatMap(control.loudness) else {
                    consider(4, control, bytes)   // not known: before routing opens anything
                    continue
                }
                consider(new < old ? 0 : new == old ? 4 : 6, control, bytes)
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
