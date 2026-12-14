import Foundation

public enum HangAction: Equatable, Sendable {
    /// Main queue unresponsive for at least 5 s: log the run-state snapshot.
    case logSnapshot(seconds: Int)
    /// Unresponsive for at least 20 s: write hang-marker.txt.
    case writeMarker(seconds: Int)
    /// Main queue answered again after a logged hang.
    case recovered(seconds: Int)
}

/// Pure thresholds, driven by a clock. Each hang logs once and marks once.
public struct HangWatchdogState: Sendable {
    public static let logAfter: TimeInterval = 5
    public static let markerAfter: TimeInterval = 20
    /// A tick this much later than the one-second interval means the timer was deferred, not that the main queue is stuck.
    public static let lateTickAfter: TimeInterval = 3

    public private(set) var lastPong: Date
    public private(set) var isPaused = false
    private var logged = false
    private var marked = false
    private var lastCheck: Date

    public init(now: Date) {
        lastPong = now
        lastCheck = now
    }

    public func lag(at now: Date) -> TimeInterval {
        max(0, now.timeIntervalSince(lastPong))
    }

    public mutating func check(at now: Date) -> [HangAction] {
        if isPaused { return [] }
        let gap = now.timeIntervalSince(lastCheck)
        lastCheck = now
        if gap > Self.lateTickAfter {
            lastPong = now
            return []
        }
        let seconds = lag(at: now)
        var actions: [HangAction] = []
        if seconds >= Self.logAfter, !logged {
            logged = true
            actions.append(.logSnapshot(seconds: Int(seconds)))
        }
        if seconds >= Self.markerAfter, !marked {
            marked = true
            actions.append(.writeMarker(seconds: Int(seconds)))
        }
        return actions
    }

    public mutating func pong(at now: Date) -> [HangAction] {
        let seconds = lag(at: now)
        let actions: [HangAction] = logged ? [.recovered(seconds: Int(seconds))] : []
        logged = false
        marked = false
        lastPong = now
        return actions
    }

    /// Sleep: stop counting. Wake: start fresh so sleep time is not a hang.
    public mutating func pause() {
        isPaused = true
    }

    public mutating func resume(at now: Date) {
        isPaused = false
        logged = false
        marked = false
        lastPong = now
        lastCheck = now
    }
}

/// A utility-queue timer pings the main queue each second and reports threshold actions.
/// No stack capture.
public final class HangWatchdog: @unchecked Sendable {
    private let lock = NSLock()
    private var state: HangWatchdogState
    private let now: @Sendable () -> Date
    private let pingMain: @Sendable (@escaping @Sendable () -> Void) -> Void
    private let onAction: @Sendable (HangAction) -> Void
    private var timer: DispatchSourceTimer?

    public init(
        now: @escaping @Sendable () -> Date = { Date() },
        pingMain: @escaping @Sendable (@escaping @Sendable () -> Void) -> Void = { DispatchQueue.main.async(execute: $0) },
        onAction: @escaping @Sendable (HangAction) -> Void
    ) {
        self.now = now
        self.pingMain = pingMain
        self.onAction = onAction
        state = HangWatchdogState(now: now())
    }

    public func start(interval: TimeInterval = 1) {
        lock.lock()
        defer { lock.unlock() }
        guard timer == nil else { return }
        let source = DispatchSource.makeTimerSource(queue: DispatchQueue.global(qos: .utility))
        source.schedule(deadline: .now() + interval, repeating: interval)
        source.setEventHandler { [weak self] in self?.tick() }
        timer = source
        source.resume()
    }

    public func stop() {
        lock.lock()
        let source = timer
        timer = nil
        lock.unlock()
        source?.cancel()
    }

    public func pause() {
        lock.lock()
        state.pause()
        lock.unlock()
    }

    public func resume() {
        lock.lock()
        state.resume(at: now())
        lock.unlock()
    }

    /// Seconds since the main queue last answered.
    public var mainQueueLag: TimeInterval {
        lock.lock()
        defer { lock.unlock() }
        return state.lag(at: now())
    }

    /// One timer tick: report thresholds, then ping the main queue.
    public func tick() {
        lock.lock()
        let actions = state.check(at: now())
        lock.unlock()
        actions.forEach(onAction)
        pingMain { [weak self] in self?.pong() }
    }

    func pong() {
        lock.lock()
        let actions = state.pong(at: now())
        lock.unlock()
        actions.forEach(onAction)
    }
}
