import XCTest
@testable import CueFluxMojaveCore

final class OptimizeRunStateTests: XCTestCase {
    func testNumberingAdvancesOncePerPath() {
        var numbering = OptimizeFileNumbering()
        numbering.beginRun()
        numbering.noteFile(path: "/films/a.mkv")
        XCTAssertEqual(numbering.index, 1)
        XCTAssertEqual(numbering.completed, 0)
        numbering.noteFile(path: "/films/a.mkv")
        XCTAssertEqual(numbering.index, 1)
        numbering.noteFile(path: "/films/b.mkv")
        XCTAssertEqual(numbering.index, 2)
        XCTAssertEqual(numbering.completed, 1)
        XCTAssertEqual(numbering.displayIndex(total: 4), 2)
    }

    func testRepeatedFirstFileOfTheNextRunCountsFromOne() {
        var numbering = OptimizeFileNumbering()
        numbering.beginRun()
        numbering.noteFile(path: "/films/a.mkv")
        numbering.noteFile(path: "/films/b.mkv")
        XCTAssertEqual(numbering.index, 2)

        numbering.beginRun()
        numbering.noteFile(path: "/films/b.mkv")
        XCTAssertEqual(numbering.index, 1)
        XCTAssertEqual(numbering.currentPath, "/films/b.mkv")
        XCTAssertEqual(numbering.completed, 0)
        XCTAssertEqual(numbering.displayIndex(total: 2), 1)

        numbering.noteFile(path: "/films/a.mkv")
        XCTAssertEqual(numbering.index, 2)
        XCTAssertEqual(numbering.displayIndex(total: 2), 2)
    }

    func testDisplayIndexClampsEmptyAndPastTheEnd() {
        var numbering = OptimizeFileNumbering()
        XCTAssertEqual(numbering.displayIndex(total: 0), 1)
        numbering.beginRun()
        numbering.noteFile(path: "/films/a.mkv")
        XCTAssertEqual(numbering.displayIndex(total: 1), 1)
    }

    func testOrdinaryChangesScheduleASingleRefresh() {
        var coalescer = RefreshCoalescer()
        XCTAssertEqual(coalescer.noteChange(immediate: false), .schedule(delay: RefreshCoalescer.interval))
        XCTAssertEqual(coalescer.noteChange(immediate: false), .alreadyScheduled)
        XCTAssertEqual(coalescer.noteChange(immediate: false), .alreadyScheduled)
        XCTAssertTrue(coalescer.performScheduled())
        XCTAssertFalse(coalescer.performScheduled())
        XCTAssertEqual(coalescer.noteChange(immediate: false), .schedule(delay: RefreshCoalescer.interval))
    }

    func testImmediateChangeRefreshesNowAndDropsThePendingTick() {
        var coalescer = RefreshCoalescer()
        XCTAssertEqual(coalescer.noteChange(immediate: false), .schedule(delay: 0.1))
        XCTAssertEqual(coalescer.noteChange(immediate: true), .refreshNow)
        XCTAssertFalse(coalescer.performScheduled())
        XCTAssertEqual(coalescer.noteChange(immediate: true), .refreshNow)
    }
}
