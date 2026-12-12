import XCTest
@testable import CueFluxMojaveCore

final class DiagnosticsTests: XCTestCase {
    private func paths() throws -> DiagnosticsPaths {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("mj-diag-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: nil)
        return DiagnosticsPaths(folder: folder)
    }

    private func snapshot(_ activity: String) -> RunSnapshot {
        return RunSnapshot(launch: "A", appVersion: "1.4.0", appBuild: "7", processID: 7,
                           launched: Date(timeIntervalSince1970: 0), written: Date(timeIntervalSince1970: 3), activity: activity)
    }

    func testCleanQuitReportsNothing() throws {
        let p = try paths()
        XCTAssertNil(ExitMarker.takeReport(p))
        XCTAssertTrue(ExitMarker.write(snapshot("idle"), to: p))
        ExitMarker.clear(p)
        ExitMarker.refresh(snapshot("late"), at: p)
        XCTAssertNil(ExitMarker.takeReport(p))
    }

    func testLeftoverMarkerIsUnexplainedAndKeepsTheSnapshot() throws {
        let p = try paths()
        ExitMarker.write(snapshot("idle"), to: p)
        ExitMarker.refresh(snapshot("optimizing 1 of 2"), at: p)
        let report = try XCTUnwrap(ExitMarker.takeReport(p))
        XCTAssertEqual(report.exit, .unexplained)
        XCTAssertEqual(report.snapshot?.activity, "optimizing 1 of 2")
        XCTAssertEqual(report.attachments.map { $0.lastPathComponent }, ["running.json"])
        ExitMarker.clearLastRun(p)
        XCTAssertNil(ExitMarker.takeReport(p))
    }

    func testCrashAndHangFilesDecideTheKind() throws {
        XCTAssertEqual(ExitMarker.classify(marker: true, crash: true, hang: true), .crashed)
        XCTAssertEqual(ExitMarker.classify(marker: false, crash: false, hang: true), .hung)
        XCTAssertNil(ExitMarker.classify(marker: false, crash: false, hang: false))
        let p = try paths()
        ExitMarker.write(snapshot("idle"), to: p)
        BreadcrumbText.append("Main queue unresponsive 20 s\n", to: p.hang)
        let report = try XCTUnwrap(ExitMarker.takeReport(p))
        XCTAssertEqual(report.exit, .hung)
        XCTAssertEqual(Set(report.attachments.map { $0.lastPathComponent }), ["running.json", "hang-marker.txt"])
    }

    func testExceptionAndRunText() {
        XCTAssertEqual(BreadcrumbText.exception(name: "N", reason: nil, stack: ["0 a"], at: Date(timeIntervalSince1970: 0)),
                       "Uncaught exception at 1970-01-01T00:00:00Z\nName: N\nReason: none\nStack:\n0 a\n")
        XCTAssertEqual(BreadcrumbText.caughtException(name: "N", reason: "r"), "Exception reported: N: r")
        XCTAssertEqual(BreadcrumbText.fileEnded("A.mkv", outcome: "optimized", seconds: 2), "File end: A.mkv, optimized, 2.0 s")
        XCTAssertEqual(BreadcrumbText.runBegan(files: 2, originals: "Trash", volume: "hdd"), "Run start: 2 files, originals Trash, volume hdd")
    }

    func testTallyHeartbeat() {
        let tally = RunEventTally()
        let start = Date(timeIntervalSince1970: 100)
        tally.noteEmitted(isProgress: true, at: start)
        tally.noteEmitted(isProgress: false, at: start)
        tally.noteApplied()
        tally.noteRefresh()
        XCTAssertEqual(tally.heartbeat(mainLag: 0.5, now: start.addingTimeInterval(1.5)),
                       "Heartbeat: emitted 2, applied 1, refreshes 1, since mkclean tick 1.5 s, main lag 0.50 s")
        tally.reset()
        XCTAssertEqual(tally.heartbeat(mainLag: 0), "Heartbeat: emitted 0, applied 0, refreshes 0, since mkclean tick none, main lag 0.00 s")
    }

    func testMonitorStallsAtFiveMarksAtTwentyAndAnswers() {
        var now = Date(timeIntervalSince1970: 0)
        var events: [MonitorEvent] = []
        var held: [() -> Void] = []
        let monitor = UnresponsiveMonitor(clock: { now }, post: { held.append($0) }, report: { events.append($0) })
        for _ in 0..<22 {
            now = now.addingTimeInterval(1)
            monitor.sample()
        }
        XCTAssertEqual(events, [.stalled(5), .markerDue(20)])
        held.forEach { $0() }
        XCTAssertEqual(events.last, .answeredAfter(22))
        XCTAssertEqual(monitor.waiting, 0)
    }

    func testMonitorSkipsSleep() {
        var now = Date(timeIntervalSince1970: 0)
        var events: [MonitorEvent] = []
        let monitor = UnresponsiveMonitor(clock: { now }, post: { _ in }, report: { events.append($0) })
        monitor.willSleep()
        now = now.addingTimeInterval(60)
        monitor.sample()
        monitor.didWake()
        now = now.addingTimeInterval(4)
        monitor.sample()
        XCTAssertEqual(events, [])
    }

    func testRealHomeIsAbsolute() {
        XCTAssertTrue(DiagnosticsPaths.realHome().hasPrefix("/"))
    }
}
