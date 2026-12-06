import Foundation

/// Limits how many MKV files are read at once during a scan.
///
/// TODO: #14: route through MediaCore.VolumeReadGate once PR #92 merges.
/// Replacing `BoundedCuesReadScheduler` with a gate-backed scheduler is the whole wiring change.
public protocol CuesReadScheduling: Sendable {
    func inspect(_ url: URL) async -> CuesInspection
}

public actor CuesReadLimiter {
    private var slots: Int
    private var waiters: [CheckedContinuation<Void, Never>] = []

    public init(limit: Int) {
        slots = max(1, limit)
    }

    public func acquire() async {
        if slots > 0 {
            slots -= 1
            return
        }
        await withCheckedContinuation { continuation in
            waiters.append(continuation)
        }
    }

    public func release() {
        if waiters.isEmpty {
            slots += 1
        } else {
            waiters.removeFirst().resume()
        }
    }
}

/// Default scheduler: at most `limit` inspections run at once (4 unless a test says otherwise).
public final class BoundedCuesReadScheduler: CuesReadScheduling, Sendable {
    private let limiter: CuesReadLimiter
    private let inspector: CuesInspector

    public init(limit: Int = 4, inspector: CuesInspector = CuesInspector()) {
        limiter = CuesReadLimiter(limit: limit)
        self.inspector = inspector
    }

    public func inspect(_ url: URL) async -> CuesInspection {
        // TODO: #14: route through MediaCore.VolumeReadGate once PR #92 merges.
        await limiter.acquire()
        let inspection = inspector.inspect(url: url)
        await limiter.release()
        return inspection
    }
}
