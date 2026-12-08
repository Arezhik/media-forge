import Foundation

/// Limits how many MKV files are read at once during a scan.
/// Each inspection takes a `VolumeReadGate` permit: one file at a time on a
/// hard drive, a network share, or an unknown volume, and in parallel on an SSD.
public protocol CuesReadScheduling: Sendable {
    func inspect(_ url: URL, completion: @escaping @Sendable (CuesInspection) -> Void)
    /// One debug-log line per volume for this scan. The default records nothing.
    func noteReadGate(for paths: [String])
}

extension CuesReadScheduling {
    public func noteReadGate(for paths: [String]) {}
}

public final class CuesReadLimiter: @unchecked Sendable {
    private let lock = NSLock()
    private var slots: Int
    private var waiters: [@Sendable () -> Void] = []

    public init(limit: Int) {
        slots = max(1, limit)
    }

    public func acquire(completion: @escaping @Sendable () -> Void) {
        lock.lock()
        if slots > 0 {
            slots -= 1
            lock.unlock()
            completion()
            return
        }
        waiters.append(completion)
        lock.unlock()
    }

    public func release() {
        lock.lock()
        if waiters.isEmpty {
            slots += 1
            lock.unlock()
            return
        }
        let next = waiters.removeFirst()
        lock.unlock()
        next()
    }
}

/// Default scheduler. Slow volumes are serialized by `VolumeReadGate`.
/// `limit` is an extra cap so an SSD does not open every file at once.
public final class BoundedCuesReadScheduler: CuesReadScheduling, @unchecked Sendable {
    private let gate: VolumeReadGate
    private let limiter: CuesReadLimiter
    private let read: @Sendable (URL) -> CuesInspection

    public init(
        limit: Int = 4,
        inspector: CuesInspector = CuesInspector(),
        gate: VolumeReadGate = VolumeReadGate()
    ) {
        self.gate = gate
        self.limiter = CuesReadLimiter(limit: limit)
        self.read = { url in inspector.inspect(url: url) }
    }

    /// Test seam. `read` replaces the file inspection so a classifier can
    /// show serialized network reads and overlapping SSD reads.
    public init(
        limit: Int = 4,
        gate: VolumeReadGate,
        read: @escaping @Sendable (URL) -> CuesInspection
    ) {
        self.gate = gate
        self.limiter = CuesReadLimiter(limit: limit)
        self.read = read
    }

    public var readGate: VolumeReadGate { gate }

    public func noteReadGate(for paths: [String]) {
        for decision in VolumeReadLog.decisions(for: paths, classifier: gate.classifier) {
            DebugLog.shared.record(.mkv, decision.logLine)
        }
    }

    public func inspect(_ url: URL, completion: @escaping @Sendable (CuesInspection) -> Void) {
        limiter.acquire {
            let inspection = self.gate.withPermit(for: url.path) {
                self.read(url)
            }
            self.limiter.release()
            completion(inspection)
        }
    }
}
