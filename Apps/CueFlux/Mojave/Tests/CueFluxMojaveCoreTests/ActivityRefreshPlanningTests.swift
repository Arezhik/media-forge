import XCTest
@testable import CueFluxMojaveCore

final class ActivityRefreshPlanningTests: XCTestCase {
    func testWaitingAssignmentsNotifyOnce() {
        var burst = ActivityRefreshBurst()
        var map: [String: OptimizeActivity] = [:]
        var notifies = 0
        for index in 0..<40 {
            var next = map
            next["file-\(index)"] = .waiting
            if burst.note(old: map, new: next) {
                notifies += 1
            }
            map = next
        }
        XCTAssertEqual(notifies, 1)
        XCTAssertEqual(burst.notifications, 1)
        XCTAssertEqual(burst.changedKeys.count, 40)
        XCTAssertFalse(burst.coalesce)
        XCTAssertFalse(burst.rowScoped)
        XCTAssertFalse(burst.recountHeader)
    }

    func testOneWaitingMapCoversEveryFile() {
        let keys = (0..<25).map { "path-\($0)" }
        let map = OptimizeActivityMap.waiting(keys)
        XCTAssertEqual(map.count, 25)
        XCTAssertEqual(Set(map.keys), Set(keys))
        XCTAssertTrue(map.values.allSatisfy { $0 == .waiting })
        let plan = ActivityRefreshPlanning.plan(old: [:], new: map)
        XCTAssertFalse(plan.coalesce)
        XCTAssertFalse(plan.rowScoped)
        XCTAssertEqual(plan.changedKeys.count, 25)
    }

    func testProgressEventsCoalesceUntilDelivered() {
        var burst = ActivityRefreshBurst()
        let waiting = ["a": OptimizeActivity.waiting]
        let optimizing = ["a": OptimizeActivity.optimizing(nil)]
        XCTAssertTrue(ActivityRefreshPlanning.coalesces(.optimizing(nil)))
        XCTAssertTrue(ActivityRefreshPlanning.coalesces(.verifying))
        XCTAssertFalse(ActivityRefreshPlanning.coalesces(.optimized))
        XCTAssertFalse(ActivityRefreshPlanning.coalesces(.waiting))
        XCTAssertTrue(burst.note(old: waiting, new: optimizing))
        XCTAssertTrue(burst.coalesce)
        XCTAssertTrue(burst.rowScoped)
        XCTAssertFalse(burst.recountHeader)
        let verifying = ["a": OptimizeActivity.verifying]
        XCTAssertFalse(burst.note(old: optimizing, new: verifying))
        XCTAssertEqual(burst.notifications, 1)
        XCTAssertTrue(burst.coalesce)
        XCTAssertEqual(burst.changedKeys, ["a"])
    }

    func testOptimizedRowIsImmediateAndRecountsTheHeader() {
        var burst = ActivityRefreshBurst()
        let old = ["a": OptimizeActivity.optimizing(nil)]
        let optimized = ["a": OptimizeActivity.optimized]
        XCTAssertTrue(burst.note(old: old, new: optimized))
        XCTAssertFalse(burst.coalesce)
        XCTAssertTrue(burst.rowScoped)
        XCTAssertTrue(burst.recountHeader)
    }

    func testFailedRowIsImmediateWithoutAHeaderRecount() {
        var burst = ActivityRefreshBurst()
        let old = ["a": OptimizeActivity.verifying]
        let failed = ["a": OptimizeActivity.failed(OptimizeFailure.mkclean(code: 2))]
        XCTAssertFalse(ActivityRefreshPlanning.coalesces(.failed(OptimizeFailure.mkclean(code: 2))))
        XCTAssertTrue(burst.note(old: old, new: failed))
        XCTAssertFalse(burst.coalesce)
        XCTAssertTrue(burst.rowScoped)
        XCTAssertFalse(burst.recountHeader)
    }

    func testWaitingThenProgressBeforeRedrawStaysFull() {
        var pending = PendingTableRedraw(scope: .rows([], recountHeader: false))
        pending.resetFull()
        let waiting = OptimizeActivityMap.waiting(["a", "b", "c"])
        pending.note(plan: ActivityRefreshPlanning.plan(old: [:], new: waiting))
        var optimizing = waiting
        optimizing["b"] = .optimizing(nil)
        pending.note(plan: ActivityRefreshPlanning.plan(old: waiting, new: optimizing))
        XCTAssertEqual(pending.take(), .full)
    }

    func testFinishedFileRedrawsTheWholeTable() {
        var pending = PendingTableRedraw(scope: .rows(["a"], recountHeader: false))
        let old = ["a": OptimizeActivity.optimizing(nil), "b": OptimizeActivity.waiting]
        var done = old
        done["a"] = .optimized
        pending.note(plan: ActivityRefreshPlanning.plan(old: old, new: done))
        XCTAssertEqual(pending.take(), .full)
    }

    func testFailedFileRedrawsTheWholeTable() {
        var pending = PendingTableRedraw(scope: .rows(["a"], recountHeader: false))
        let old = ["a": OptimizeActivity.verifying]
        let failed = ["a": OptimizeActivity.failed(OptimizeFailure.mkclean(code: 2))]
        pending.note(plan: ActivityRefreshPlanning.plan(old: old, new: failed))
        XCTAssertEqual(pending.take(), .full)
    }

    func testProgressTickRedrawsOnlyTheChangedRow() {
        var pending = PendingTableRedraw(scope: .rows([], recountHeader: false))
        let old = ["a": OptimizeActivity.waiting, "b": OptimizeActivity.waiting]
        var next = old
        next["a"] = .optimizing(nil)
        pending.note(plan: ActivityRefreshPlanning.plan(old: old, new: next))
        var verifying = next
        verifying["a"] = .verifying
        pending.note(plan: ActivityRefreshPlanning.plan(old: next, new: verifying))
        XCTAssertEqual(pending.take(), .rows(["a"], recountHeader: false))
    }

    func testRowRequestsMergeUntilDrawn() {
        var pending = PendingTableRedraw(scope: .rows([], recountHeader: false))
        pending.noteRows(["a"], recountHeader: false)
        pending.noteRows(["b"], recountHeader: true)
        XCTAssertEqual(pending.take(), .rows(["a", "b"], recountHeader: true))
        XCTAssertEqual(pending.take(), .rows([], recountHeader: false))
    }
}
