import Foundation

public enum MonitorEvent: Equatable {
    /// 5 s without an answer from the main queue.
    case stalled(Int)
    /// 20 s without an answer: write the hang file.
    case markerDue(Int)
    /// The main queue answered after a stall.
    case answeredAfter(Int)
}

/// Watches the main queue from a utility queue. Each `sample` posts a ping; the ping's
/// `answered` call resets the wait. Sleep is not a hang.
public final class UnresponsiveMonitor: @unchecked Sendable {
    public static let stallSeconds: TimeInterval = 5
    public static let markerSeconds: TimeInterval = 20
    /// A timer tick this much later than one second after the previous tick means the timer was deferred, not that the main queue is stuck.
    public static let lateTickSeconds: TimeInterval = 3

    private let lock = NSLock()
    private let clock: () -> Date
    private let post: (@escaping () -> Void) -> Void
    private let report: (MonitorEvent) -> Void
    private var lastAnswer: Date
    private var lastSample: Date
    private var sleeping = false
    private var reportedStall = false
    private var reportedMarker = false
    private var timer: DispatchSourceTimer?

    public init(
        clock: @escaping () -> Date = { Date() },
        post: @escaping (@escaping () -> Void) -> Void = { DispatchQueue.main.async(execute: $0) },
        report: @escaping (MonitorEvent) -> Void
    ) {
        self.clock = clock
        self.post = post
        self.report = report
        lastAnswer = clock()
        lastSample = lastAnswer
    }

    public var waiting: TimeInterval {
        lock.lock()
        defer { lock.unlock() }
        return max(0, clock().timeIntervalSince(lastAnswer))
    }

    public func begin() {
        lock.lock()
        defer { lock.unlock() }
        if timer != nil { return }
        let source = DispatchSource.makeTimerSource(queue: DispatchQueue.global(qos: .utility))
        source.schedule(deadline: .now() + 1, repeating: 1)
        source.setEventHandler { [weak self] in self?.sample() }
        timer = source
        source.resume()
    }

    public func end() {
        lock.lock()
        let source = timer
        timer = nil
        lock.unlock()
        source?.cancel()
    }

    public func willSleep() {
        lock.lock()
        sleeping = true
        lock.unlock()
    }

    public func didWake() {
        lock.lock()
        sleeping = false
        reportedStall = false
        reportedMarker = false
        let now = clock()
        lastAnswer = now
        lastSample = now
        lock.unlock()
    }

    /// One timer tick: report crossed thresholds, then ping the main queue.
    public func sample() {
        lock.lock()
        var events: [MonitorEvent] = []
        let now = clock()
        let gap = now.timeIntervalSince(lastSample)
        lastSample = now
        if gap > Self.lateTickSeconds {
            lastAnswer = now
        } else if !sleeping {
            let waited = now.timeIntervalSince(lastAnswer)
            if waited >= Self.stallSeconds && !reportedStall {
                reportedStall = true
                events.append(.stalled(Int(waited)))
            }
            if waited >= Self.markerSeconds && !reportedMarker {
                reportedMarker = true
                events.append(.markerDue(Int(waited)))
            }
        }
        lock.unlock()
        for event in events { report(event) }
        post { [weak self] in self?.answered() }
    }

    func answered() {
        lock.lock()
        let now = clock()
        let waited = Int(max(0, now.timeIntervalSince(lastAnswer)))
        let wasStalled = reportedStall
        reportedStall = false
        reportedMarker = false
        lastAnswer = now
        lock.unlock()
        if wasStalled { report(.answeredAfter(waited)) }
    }
}
