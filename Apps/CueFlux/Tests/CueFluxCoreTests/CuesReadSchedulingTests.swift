import XCTest
@testable import CueFluxCore

final class CuesReadSchedulingTests: XCTestCase {
    func testLimiterKeepsASingleReadInFlight() async {
        let limiter = CuesReadLimiter(limit: 1)
        let box = OverlapBox()
        await withTaskGroup(of: Void.self) { group in
            for _ in 0..<4 {
                group.addTask {
                    await limiter.acquire()
                    box.enter()
                    try? await Task.sleep(nanoseconds: 20_000_000)
                    box.leave()
                    await limiter.release()
                }
            }
        }
        XCTAssertEqual(box.maxSeen, 1)
    }
}

private final class OverlapBox: @unchecked Sendable {
    private let lock = NSLock()
    private var current = 0
    private var seen = 0

    var maxSeen: Int {
        lock.lock()
        defer { lock.unlock() }
        return seen
    }

    func enter() {
        lock.lock()
        current += 1
        if current > seen { seen = current }
        lock.unlock()
    }

    func leave() {
        lock.lock()
        current -= 1
        lock.unlock()
    }
}
