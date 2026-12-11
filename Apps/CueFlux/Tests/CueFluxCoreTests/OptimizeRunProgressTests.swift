import XCTest
@testable import CueFluxCore

final class OptimizeRunProgressTests: XCTestCase {
    func testCounterNotesEachNewPathOnce() {
        var counter = OptimizeFileCounter()
        XCTAssertEqual(counter.note(path: "a"), 1)
        XCTAssertEqual(counter.note(path: "a"), 1)
        XCTAssertEqual(counter.note(path: "b"), 2)
    }

    func testCounterBeginRunNumbersTheNextRunFromOne() {
        var counter = OptimizeFileCounter()
        XCTAssertEqual(counter.note(path: "a"), 1)
        XCTAssertEqual(counter.note(path: "b"), 2)

        counter.beginRun()
        XCTAssertEqual(counter.index, 0)
        XCTAssertNil(counter.currentPath)

        XCTAssertEqual(counter.note(path: "a"), 1)
        XCTAssertEqual(counter.note(path: "b"), 2)
    }

    func testGateCoalescesOffersInsideTheInterval() {
        var gate = ProgressRefreshGate()
        let base = Date(timeIntervalSinceReferenceDate: 1000)

        XCTAssertEqual(gate.offer(at: base), .apply)
        assertSchedule(gate.offer(at: base.addingTimeInterval(0.04)), after: 0.06)
        XCTAssertEqual(gate.offer(at: base.addingTimeInterval(0.05)), .wait)

        gate.flushed(at: base.addingTimeInterval(0.1))
        assertSchedule(gate.offer(at: base.addingTimeInterval(0.12)), after: 0.08)
        XCTAssertEqual(gate.offer(at: base.addingTimeInterval(0.3)), .apply)
    }

    func testGateForceAppliesInsideTheInterval() {
        var gate = ProgressRefreshGate()
        let base = Date(timeIntervalSinceReferenceDate: 1000)

        XCTAssertEqual(gate.offer(at: base), .apply)
        XCTAssertEqual(gate.offer(at: base.addingTimeInterval(0.01), force: true), .apply)
        assertSchedule(gate.offer(at: base.addingTimeInterval(0.02)), after: 0.09)
    }

    func testGateResetMakesTheNextOfferApply() {
        var gate = ProgressRefreshGate()
        let base = Date(timeIntervalSinceReferenceDate: 1000)

        XCTAssertEqual(gate.offer(at: base), .apply)
        gate.reset()
        XCTAssertEqual(gate.offer(at: base.addingTimeInterval(0.01)), .apply)
    }

    func testGateIntervalDefaultsToOneTenthOfASecond() {
        XCTAssertEqual(ProgressRefreshGate().interval, 0.1, accuracy: 0.000_001)
    }

    private func assertSchedule(
        _ verdict: ProgressRefreshGate.Verdict,
        after expected: TimeInterval,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        switch verdict {
        case let .schedule(after):
            XCTAssertEqual(after, expected, accuracy: 0.000_001, file: file, line: line)
        case .apply, .wait:
            XCTFail("expected schedule, got \(verdict)", file: file, line: line)
        }
    }
}
