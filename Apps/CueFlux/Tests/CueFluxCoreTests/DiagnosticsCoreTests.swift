import XCTest
@testable import CueFluxCore

private final class FakeClock: @unchecked Sendable {
    private let lock = NSLock()
    private var value = Date(timeIntervalSince1970: 1_000)
    var now: Date { lock.lock(); defer { lock.unlock() }; return value }
    func advance(_ seconds: TimeInterval) { lock.lock(); value += seconds; lock.unlock() }
}

private final class Recorder: @unchecked Sendable {
    private let lock = NSLock()
    private var items: [HangAction] = []
    private var pings: [@Sendable () -> Void] = []
    var actions: [HangAction] { lock.lock(); defer { lock.unlock() }; return items }
    func add(_ action: HangAction) { lock.lock(); items.append(action); lock.unlock() }
    func hold(_ ping: @escaping @Sendable () -> Void) { lock.lock(); pings.append(ping); lock.unlock() }
    func runPings() { lock.lock(); let held = pings; pings = []; lock.unlock(); held.forEach { $0() } }
}

final class DiagnosticsCoreTests: XCTestCase {
    private func tempDir() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("diag-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func snapshot(_ state: String) -> RunStateSnapshot {
        RunStateSnapshot(launchID: "L1", version: "1.5.0", build: "9", pid: 42,
                         startedAt: Date(timeIntervalSince1970: 0), updatedAt: Date(timeIntervalSince1970: 5), state: state)
    }

    func testCleanQuitLeavesNothingToReport() throws {
        let marker = CleanExitMarker(directory: try tempDir())
        XCTAssertNil(marker.collectPreviousRun())
        try marker.begin(snapshot("idle"))
        marker.end()
        XCTAssertNil(CleanExitMarker(directory: marker.directory).collectPreviousRun())
    }

    func testLeftoverMarkerIsAnUnknownExitWithTheLastSnapshot() throws {
        let marker = CleanExitMarker(directory: try tempDir())
        try marker.begin(snapshot("idle"))
        marker.update(snapshot("optimizing 2 of 5"))
        let diagnosis = try XCTUnwrap(CleanExitMarker(directory: marker.directory).collectPreviousRun())
        XCTAssertEqual(diagnosis.kind, .unknown)
        XCTAssertEqual(diagnosis.lastSnapshot?.state, "optimizing 2 of 5")
        XCTAssertEqual(diagnosis.files.map(\.lastPathComponent), ["running.json"])
        XCTAssertFalse(FileManager.default.fileExists(atPath: marker.runningURL.path))
        let again = try XCTUnwrap(marker.collectPreviousRun())
        XCTAssertEqual(again.kind, .unknown)
        XCTAssertEqual(again.lastSnapshot?.state, "optimizing 2 of 5")
        marker.clearPreviousRun()
        XCTAssertNil(marker.collectPreviousRun())
    }

    func testBreadcrumbMeansCrashAndHangMarkerMeansHang() throws {
        XCTAssertEqual(LaunchDiagnosis.kind(hasRunning: true, hasBreadcrumb: true, hasHangMarker: true), .crash)
        XCTAssertEqual(LaunchDiagnosis.kind(hasRunning: true, hasBreadcrumb: false, hasHangMarker: true), .hang)
        XCTAssertEqual(LaunchDiagnosis.kind(hasRunning: true, hasBreadcrumb: false, hasHangMarker: false), .unknown)
        XCTAssertNil(LaunchDiagnosis.kind(hasRunning: false, hasBreadcrumb: false, hasHangMarker: false))
        let marker = CleanExitMarker(directory: try tempDir())
        try marker.begin(snapshot("idle"))
        CrashBreadcrumb.append("boom\n", to: marker.crashBreadcrumbURL)
        let diagnosis = try XCTUnwrap(marker.collectPreviousRun())
        XCTAssertEqual(diagnosis.kind, .crash)
        XCTAssertEqual(Set(diagnosis.files.map(\.lastPathComponent)), ["running.json", "crash-breadcrumb.txt"])
    }

    func testExceptionTextListsNameReasonAndStack() {
        let text = CrashBreadcrumb.exceptionText(name: "NSRangeException", reason: "index 3 beyond bounds",
                                                 symbols: ["0 CueFlux a", "1 CueFlux b"], date: Date(timeIntervalSince1970: 0))
        XCTAssertEqual(text, "Uncaught exception at 1970-01-01T00:00:00Z\nName: NSRangeException\nReason: index 3 beyond bounds\nStack:\n0 CueFlux a\n1 CueFlux b\n")
        XCTAssertEqual(CrashBreadcrumb.reportedExceptionLine(name: "X", reason: nil), "Exception reported: X: no reason")
    }

    func testAppendAddsToAnExistingBreadcrumb() throws {
        let url = try tempDir().appendingPathComponent("crash-breadcrumb.txt")
        CrashBreadcrumb.append("one\n", to: url)
        CrashBreadcrumb.append("two\n", to: url)
        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), "one\ntwo\n")
    }

    func testWatchdogLogsAtFiveMarksAtTwentyAndRecovers() {
        let clock = FakeClock()
        let recorder = Recorder()
        let watchdog = HangWatchdog(now: { clock.now }, pingMain: { recorder.hold($0) }, onAction: { recorder.add($0) })
        for _ in 0..<25 {
            clock.advance(1)
            watchdog.tick()
        }
        XCTAssertEqual(recorder.actions, [.logSnapshot(seconds: 5), .writeMarker(seconds: 20)])
        recorder.runPings()
        XCTAssertEqual(recorder.actions.last, .recovered(seconds: 25))
        XCTAssertEqual(watchdog.mainQueueLag, 0)
    }

    func testWatchdogIgnoresSleep() {
        var state = HangWatchdogState(now: Date(timeIntervalSince1970: 0))
        state.pause()
        XCTAssertEqual(state.check(at: Date(timeIntervalSince1970: 100)), [])
        state.resume(at: Date(timeIntervalSince1970: 100))
        XCTAssertEqual(state.check(at: Date(timeIntervalSince1970: 101)), [])
        XCTAssertEqual(state.check(at: Date(timeIntervalSince1970: 102)), [])
        XCTAssertEqual(state.check(at: Date(timeIntervalSince1970: 103)), [])
        XCTAssertEqual(state.check(at: Date(timeIntervalSince1970: 104)), [])
        XCTAssertEqual(state.check(at: Date(timeIntervalSince1970: 105)), [.logSnapshot(seconds: 5)])
    }

    func testRunBreadcrumbText() {
        XCTAssertEqual(RunBreadcrumbs.runStart(fileCount: 3, originals: "Trash", volumeKind: "ssd"), "Run start: 3 files, originals Trash, volume ssd")
        XCTAssertEqual(RunBreadcrumbs.fileStart("A.mkv", index: 1, of: 3), "File start 1 of 3: A.mkv")
        XCTAssertEqual(RunBreadcrumbs.fileEnd("A.mkv", result: "optimized", seconds: 12), "File end: A.mkv, optimized, 12.0 s")
        XCTAssertEqual(RunBreadcrumbs.heartbeat(emitted: 10, applied: 8, refreshes: 4, secondsSinceTick: 1.5, mainLag: 0.25),
                       "Heartbeat: emitted 10, applied 8, refreshes 4, since mkclean tick 1.5 s, main lag 0.25 s")
        XCTAssertEqual(RunBreadcrumbs.heartbeat(emitted: 0, applied: 0, refreshes: 0, secondsSinceTick: nil, mainLag: 0),
                       "Heartbeat: emitted 0, applied 0, refreshes 0, since mkclean tick none, main lag 0.00 s")
    }

    func testRealHomeIsAnAbsolutePath() {
        XCTAssertTrue(RealHome.path().hasPrefix("/"))
    }

    func testEmptyBreadcrumbIsNotACrash() throws {
        let marker = CleanExitMarker(directory: try tempDir())
        try Data().write(to: marker.crashBreadcrumbURL)
        XCTAssertNil(marker.collectPreviousRun())
        XCTAssertFalse(FileManager.default.fileExists(atPath: marker.crashBreadcrumbURL.path))
    }

    func testBreadcrumbWithContentStillCrashed() throws {
        let marker = CleanExitMarker(directory: try tempDir())
        CrashBreadcrumb.append("Fatal signal 11\n", to: marker.crashBreadcrumbURL)
        let diagnosis = try XCTUnwrap(marker.collectPreviousRun())
        XCTAssertEqual(diagnosis.kind, .crash)
        XCTAssertEqual(diagnosis.files.map(\.lastPathComponent), ["crash-breadcrumb.txt"])
        XCTAssertTrue(diagnosis.files[0].path.contains("previous-run"))
    }

    func testEmptyBreadcrumbWithHangMarkerIsAHang() throws {
        let marker = CleanExitMarker(directory: try tempDir())
        try Data().write(to: marker.crashBreadcrumbURL)
        try Data("Main queue unresponsive 20 s\n".utf8).write(to: marker.hangMarkerURL)
        let diagnosis = try XCTUnwrap(marker.collectPreviousRun())
        XCTAssertEqual(diagnosis.kind, .hang)
        XCTAssertEqual(diagnosis.files.map(\.lastPathComponent), ["hang-marker.txt"])
        XCTAssertFalse(FileManager.default.fileExists(atPath: marker.crashBreadcrumbURL.path))
    }

    func testCleanQuitClearsEmptyBreadcrumbAndHangMarker() throws {
        let marker = CleanExitMarker(directory: try tempDir())
        try marker.begin(snapshot("idle"))
        try Data().write(to: marker.crashBreadcrumbURL)
        try Data("hung\n".utf8).write(to: marker.hangMarkerURL)
        marker.end()
        XCTAssertFalse(FileManager.default.fileExists(atPath: marker.runningURL.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: marker.crashBreadcrumbURL.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: marker.hangMarkerURL.path))
        XCTAssertNil(CleanExitMarker(directory: marker.directory).collectPreviousRun())
    }

    func testCleanQuitKeepsBreadcrumbWithContent() throws {
        let marker = CleanExitMarker(directory: try tempDir())
        CrashBreadcrumb.append("Fatal signal 6\n", to: marker.crashBreadcrumbURL)
        marker.end()
        XCTAssertTrue(FileManager.default.fileExists(atPath: marker.crashBreadcrumbURL.path))
    }

    func testWatchdogIgnoresLateTicks() {
        var state = HangWatchdogState(now: Date(timeIntervalSince1970: 0))
        XCTAssertEqual(state.check(at: Date(timeIntervalSince1970: 10)), [])
        XCTAssertEqual(state.check(at: Date(timeIntervalSince1970: 31)), [])
        XCTAssertEqual(state.pong(at: Date(timeIntervalSince1970: 31)), [])
    }

    func testWatchdogStillReportsARealStallAfterALateTick() {
        var state = HangWatchdogState(now: Date(timeIntervalSince1970: 0))
        XCTAssertEqual(state.check(at: Date(timeIntervalSince1970: 10)), [])
        XCTAssertEqual(state.check(at: Date(timeIntervalSince1970: 11)), [])
        XCTAssertEqual(state.check(at: Date(timeIntervalSince1970: 12)), [])
        XCTAssertEqual(state.check(at: Date(timeIntervalSince1970: 13)), [])
        XCTAssertEqual(state.check(at: Date(timeIntervalSince1970: 14)), [])
        XCTAssertEqual(state.check(at: Date(timeIntervalSince1970: 15)), [.logSnapshot(seconds: 5)])
        for second in 16...29 {
            _ = state.check(at: Date(timeIntervalSince1970: TimeInterval(second)))
        }
        XCTAssertEqual(state.check(at: Date(timeIntervalSince1970: 30)), [.writeMarker(seconds: 20)])
    }
}
