import XCTest
import MediaCore
@testable import MKVForgeCore

/// The runner with a scripted mkvmerge and a real temporary folder tree.
final class BatchRunnerTests: XCTestCase {
    private var folders: RunFolders!

    override func setUpWithError() throws {
        folders = try RunFolders()
    }

    override func tearDown() {
        folders.remove()
    }

    private func run(
        _ jobs: [RunJob],
        _ tool: FakeMKVMerge,
        identifier: (any TrackIdentifying)? = nil,
        flagged: Int = 0,
        twoFilesAtATime: Bool = false,
        clock: @escaping @Sendable () -> Date = { Date() }
    ) async -> (BatchSummary, EventLog) {
        let runner = BatchRunner(tool: tool, identifier: identifier ?? RunFixture.identifier(for: jobs), clock: clock)
        tool.runner = runner
        let log = EventLog()
        let summary = await runner.run(jobs, flaggedCount: flagged, twoFilesAtATime: twoFilesAtATime) { log.append($0) }
        return (summary, log)
    }

    func testExit0RenamesTheTempFileToTheOutput() async throws {
        let job = try RunFixture.split("Show [é]", in: folders)
        let tool = FakeMKVMerge(["Show [é]": FakeRun(status: 0)])
        let (summary, log) = await run([job], tool)
        XCTAssertEqual(log.statuses["Show [é]"], .done(outputPath: job.outputPath))
        XCTAssertEqual(folders.names(in: "Output"), ["Show [é].mka"])
        XCTAssertEqual(folders.contents("Output/Show [é].mka"), "new output")
        XCTAssertEqual(log.events.first, .started(id: "Show [é]", index: 1, total: 1))
        XCTAssertEqual(summary.text, "Finished · 1 done")
        XCTAssertEqual(summary.outputPaths, [job.outputPath])
    }

    func testExit1KeepsTheOutputWithAWarning() async throws {
        let job = try RunFixture.split("A", in: folders)
        let warning = "Warning: '/x/A.mkv': A track with the ID 9 was requested but not found in the file. The corresponding option will be ignored."
        let tool = FakeMKVMerge(["A": FakeRun(status: 1, output: "mkvmerge v82.0\n\(warning)\n")])
        let (summary, log) = await run([job], tool)
        XCTAssertEqual(log.statuses["A"], .doneWithWarning(outputPath: job.outputPath, warnings: [warning]))
        XCTAssertEqual(log.statuses["A"]?.reasonText, warning)
        XCTAssertEqual(folders.names(in: "Output"), ["A.mka"])
        XCTAssertEqual(summary.text, "Finished · 1 done (1 with warning)")
    }

    func testExit2FailsDeletesTheTempAndTheBatchKeepsGoing() async throws {
        let a = try RunFixture.split("A", in: folders)
        let b = try RunFixture.split("B", in: folders)
        let tool = FakeMKVMerge([
            "A": FakeRun(status: 2, output: "mkvmerge v82.0\nError: The type of file '/x/A.mkv' could not be recognized.\n"),
            "B": FakeRun(status: 0),
        ])
        let (summary, log) = await run([a, b], tool, flagged: 2)
        XCTAssertEqual(log.statuses["A"], .failed(
            reason: "mkvmerge exit 2: The type of file '/x/A.mkv' could not be recognized.",
            detail: "mkvmerge v82.0\nError: The type of file '/x/A.mkv' could not be recognized."))
        XCTAssertEqual(log.statuses["B"], .done(outputPath: b.outputPath))
        XCTAssertEqual(folders.names(in: "Output"), ["B.mka"])
        XCTAssertEqual(summary.text, "Finished · 1 done · 2 flagged · 1 failed")
        XCTAssertEqual(summary.completed, 2)
    }

    func testLaunchFailureFailsAndTheBatchKeepsGoing() async throws {
        let a = try RunFixture.split("A", in: folders)
        let b = try RunFixture.split("B", in: folders)
        let tool = FakeMKVMerge(["A": FakeRun(throwing: .couldNotStart("mkvmerge")), "B": FakeRun()])
        let (_, log) = await run([a, b], tool)
        XCTAssertEqual(log.statuses["A"], .failed(reason: "mkvmerge could not be started", detail: "mkvmerge could not be started."))
        XCTAssertEqual(log.statuses["B"], .done(outputPath: b.outputPath))
    }

    func testAnUnexpectedExitCodeFails() async throws {
        let job = try RunFixture.split("A", in: folders)
        let (_, log) = await run([job], FakeMKVMerge(["A": FakeRun(status: 9)]))
        XCTAssertEqual(log.statuses["A"]?.reasonText, "mkvmerge stopped unexpectedly (code 9)")
        XCTAssertEqual(folders.names(in: "Output"), [], "the temp file is deleted")
    }

    func testExit0WithoutATempFileFails() async throws {
        let job = try RunFixture.split("A", in: folders)
        let (_, log) = await run([job], FakeMKVMerge(["A": FakeRun(status: 0, writesTemp: false)]))
        XCTAssertEqual(log.statuses["A"]?.reasonText, "mkvmerge finished but wrote no file")
        XCTAssertEqual(folders.names(in: "Output"), [])
    }

    func testAnOutputThatAppearsMidRunIsNeverOverwritten() async throws {
        let job = try RunFixture.split("A", in: folders)
        let (_, log) = await run([job], FakeMKVMerge(["A": FakeRun(status: 0, createsOutput: true)]))
        XCTAssertEqual(log.statuses["A"]?.reasonText, "A.mka already exists in Output folder")
        XCTAssertEqual(folders.contents("Output/A.mka"), "someone else's file")
        XCTAssertEqual(folders.names(in: "Output"), ["A.mka"], "the finished temp file is deleted")
    }

    func testAMissingInputFailsWithoutRunningMKVMerge() async throws {
        let job = try RunFixture.remux("A", in: folders)
        try FileManager.default.removeItem(atPath: try XCTUnwrap(job.mkaPath))
        let tool = FakeMKVMerge()
        let (_, log) = await run([job], tool)
        XCTAssertEqual(log.statuses["A"]?.reasonText, "A.mka is missing")
        XCTAssertTrue(tool.calls.isEmpty)
    }

    func testAFileThatChangedSinceTheScanFailsWithoutRunningMKVMerge() async throws {
        let job = try RunFixture.split("A", in: folders)
        let changed = MediaProbe.readable(MediaInfo(containerType: "Matroska", tracks: [TrackInfo(id: 0, kind: .video)]))
        let tool = FakeMKVMerge()
        let (_, log) = await run([job], tool, identifier: RunFixture.identifier(for: [job], overrides: [job.sourcePath: changed]))
        XCTAssertEqual(log.statuses["A"]?.reasonText, "Changed since the scan. Scan again.")
        XCTAssertTrue(tool.calls.isEmpty)
    }

    func testAMissingOutputFolderFailsWithoutRunningMKVMerge() async throws {
        let job = try RunFixture.split("A", in: folders)
        try FileManager.default.removeItem(atPath: folders.path("Output"))
        let tool = FakeMKVMerge()
        let (_, log) = await run([job], tool)
        XCTAssertEqual(log.statuses["A"]?.reasonText, "Output folder is missing")
        XCTAssertTrue(tool.calls.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: folders.path("Output")), "never recreated")
    }

    func testAStaleTempFileIsReplaced() async throws {
        let job = try RunFixture.split("A", in: folders)
        try folders.touch("Output/.A.partial.mka", "left over from a crash")
        let (_, log) = await run([job], FakeMKVMerge(["A": FakeRun(status: 0)]))
        XCTAssertEqual(log.statuses["A"], .done(outputPath: job.outputPath))
        XCTAssertEqual(folders.names(in: "Output"), ["A.mka"])
        XCTAssertEqual(folders.contents("Output/A.mka"), "new output")
    }

    func testTheCommandWritesToTheTempPathWithTheScannedTracks() async throws {
        let job = try RunFixture.remux("A", in: folders)
        let tool = FakeMKVMerge()
        _ = await run([job], tool)
        let expected = try MKVMergeCommand.remux(video: job.sourcePath, mka: try XCTUnwrap(job.mkaPath), output: folders.path("Output/.A.partial.mkv"), videoTracks: RunFixture.videoInfo.tracks)
        XCTAssertEqual(tool.calls, [expected])
    }

    func testCancelFinishesTheCurrentFileThenStops() async throws {
        let jobs = try ["A", "B", "C", "D"].map { try RunFixture.split($0, in: folders) }
        let tool = FakeMKVMerge(["B": FakeRun(status: 0, requestsStop: true)])
        let (summary, log) = await run(jobs, tool)
        XCTAssertEqual(log.statuses["A"], .done(outputPath: jobs[0].outputPath))
        XCTAssertEqual(log.statuses["B"], .done(outputPath: jobs[1].outputPath), "the current file finishes")
        XCTAssertEqual(log.statuses["C"], .notRun)
        XCTAssertEqual(log.statuses["D"], .notRun)
        XCTAssertEqual(tool.calls.count, 2)
        XCTAssertTrue(summary.stopped)
        XCTAssertEqual(summary.text, "Stopped · 2 of 4 complete")
        XCTAssertEqual(log.statuses["C"]?.statusText(mode: .split), "Ready")
    }

    /// Immediate cancel is the quit hard stop, but the stopped file is Ready, not Cancelled.
    func testImmediateStopDeletesTheTempKeepsFinishedFilesAndReturnsRowsToReady() async throws {
        let jobs = try ["A", "B", "C"].map { try RunFixture.split($0, in: folders) }
        let tool = FakeMKVMerge([
            "B": FakeRun(status: 0, requestsImmediateStop: true),
        ])
        let (summary, log) = await run(jobs, tool)
        XCTAssertEqual(log.statuses["A"], .done(outputPath: jobs[0].outputPath), "a finished file is kept")
        XCTAssertEqual(log.statuses["B"], .notRun)
        XCTAssertNotEqual(log.statuses["B"], .canceled)
        XCTAssertEqual(log.statuses["B"]?.statusText(mode: .split), "Ready")
        XCTAssertEqual(log.statuses["C"], .notRun)
        XCTAssertEqual(log.statuses["C"]?.statusText(mode: .split), "Ready")
        XCTAssertEqual(folders.names(in: "Output"), ["A.mka"], "B's temp is gone and A's output stays")
        XCTAssertEqual(tool.calls.count, 2, "C never starts")
        XCTAssertTrue(summary.stopped)
        XCTAssertEqual(summary.text, "Stopped · 1 of 3 complete")
    }

    func testAHardStopDeletesTheTempAndMarksTheRowCancelled() async throws {
        let jobs = try ["A", "B"].map { try RunFixture.split($0, in: folders) }
        let tool = FakeMKVMerge(["A": FakeRun(status: 0, cancelsTask: true)])
        let (summary, log) = await run(jobs, tool)
        XCTAssertEqual(log.statuses["A"], .canceled)
        XCTAssertEqual(log.statuses["B"], .notRun)
        XCTAssertEqual(folders.names(in: "Output"), [], "no temp file and no output")
        XCTAssertEqual(summary.text, "Stopped · 0 of 2 complete")
    }

    func testJobsKeepOnlyCheckedReadyRowsInOrder() {
        let info = RunFixture.splitInfo
        let scan = ScanResult(mode: .split, scannedAt: Date(), items: [
            ScanItem(baseName: "c", sourcePath: "/s/c.mkv", outputPath: "/o/c.mka", sourceInfo: info),
            ScanItem(baseName: "a", sourcePath: "/s/a.mkv", outputPath: "/o/a.mka", sourceInfo: info),
            ScanItem(baseName: "b", sourcePath: "/s/b.mkv", outputPath: "/o/b.mka", sourceInfo: info, issues: [.noAudio(fileName: "b.mkv")]),
            ScanItem(baseName: "d", sourcePath: "/s/d.mkv", outputPath: "/o/d.mka", sourceInfo: info),
        ])
        let jobs = RunJob.jobs(from: scan, checked: ["a", "b", "c"])
        XCTAssertEqual(jobs.map(\.baseName), ["a", "c"])
        XCTAssertEqual(jobs.first?.tempPath, "/o/.a.partial.mka")
        XCTAssertEqual(jobs.first?.sourceInfo, info)
    }

    func testGUIWarningAndErrorKeepTheSameReason() async throws {
        let warning = "Warning: '/x/A.mkv': A track with the ID 9 was requested but not found in the file. The corresponding option will be ignored."
        let guiWarning = "#GUI#warning '/x/A.mkv': A track with the ID 9 was requested but not found in the file. The corresponding option will be ignored."
        let warned = try RunFixture.split("A", in: folders)
        let (_, warningLog) = await run([warned], FakeMKVMerge(["A": FakeRun(status: 1, output: "mkvmerge v82.0\r\(guiWarning)\n")]))
        XCTAssertEqual(warningLog.statuses["A"]?.reasonText, warning)

        let failed = try RunFixture.split("B", in: folders)
        let (_, errorLog) = await run([failed], FakeMKVMerge(["B": FakeRun(status: 2, output: "#GUI#error The type of file '/x/B.mkv' could not be recognized.\r")]))
        XCTAssertEqual(errorLog.statuses["B"]?.reasonText, "mkvmerge exit 2: The type of file '/x/B.mkv' could not be recognized.")
    }

    func testProgressBlendsTheCurrentFileWithFinishedDurations() async throws {
        let jobs = try ["A", "B", "C"].map { try RunFixture.split($0, in: folders) }
        let origin = Date(timeIntervalSince1970: 1_700_000_000)
        // A: start, 50% at +10s, end at +16s (duration 16). Two files still queued.
        // B: start, 25% at +10s from its start, end +20s later. One file still queued.
        // C: start and end, no percent.
        // Each progress reads the clock twice: once for elapsed, once for the throttle.
        let times = [
            origin,
            origin.addingTimeInterval(10),
            origin.addingTimeInterval(10),
            origin.addingTimeInterval(16),
            origin.addingTimeInterval(16),
            origin.addingTimeInterval(26),
            origin.addingTimeInterval(26),
            origin.addingTimeInterval(36),
            origin.addingTimeInterval(36),
            origin.addingTimeInterval(36),
        ]
        let clock = ScriptedClock(times)
        let tool = FakeMKVMerge([
            "A": FakeRun(status: 0, progress: [50]),
            "B": FakeRun(status: 0, progress: [25]),
            "C": FakeRun(status: 0),
        ])
        let (_, log) = await run(jobs, tool, clock: { clock.call() })
        let captions = log.events.compactMap { event -> String? in
            if case let .progress(caption) = event { return caption }
            return nil
        }
        XCTAssertEqual(captions, ["About 50 seconds left", "About 46 seconds left"])
        XCTAssertEqual(clock.calls, times.count)
        XCTAssertEqual(log.statuses["A"], .done(outputPath: jobs[0].outputPath))
        XCTAssertFalse(tool.calls.contains { $0.contains("--gui-mode") }, "the fake sees the command, not the process flag")
    }

    func testProgressHidesAtZeroPercentAndAtOneHundred() async throws {
        let job = try RunFixture.split("A", in: folders)
        let origin = Date(timeIntervalSince1970: 1_800_000_000)
        // Each progress reads the clock twice: once for elapsed, once for the throttle.
        let times = [
            origin,
            origin.addingTimeInterval(10),
            origin.addingTimeInterval(10),
            origin.addingTimeInterval(10),
            origin.addingTimeInterval(10),
            origin.addingTimeInterval(10.05),
            origin.addingTimeInterval(10.05),
            origin.addingTimeInterval(20),
        ]
        let clock = ScriptedClock(times)
        let tool = FakeMKVMerge(["A": FakeRun(status: 0, progress: [0, 50, 100])])
        let (_, log) = await run([job], tool, clock: { clock.call() })
        let captions = log.events.compactMap { event -> String? in
            if case let .progress(caption) = event { return caption }
            return nil
        }
        XCTAssertEqual(captions, ["About 10 seconds left", ""])
        XCTAssertEqual(clock.calls, times.count)
    }

    /// The slowed mkvmerge log: 11, 29, 48, 66, 85, 99, 100 about 0.9s apart.
    /// A non-empty caption is published before 100%, and 100% publishes "".
    func testProgressSamplesSpacedLikeALongMuxShowACaptionUntilOneHundred() async throws {
        let job = try RunFixture.split("A", in: folders)
        let origin = Date(timeIntervalSince1970: 1_900_000_000)
        let percents = [11, 29, 48, 66, 85, 99, 100]
        var times = [origin]
        for index in 1...percents.count {
            let sample = origin.addingTimeInterval(0.9 * Double(index))
            times.append(sample) // elapsed
            times.append(sample) // wall clock for the throttle
        }
        times.append(origin.addingTimeInterval(0.9 * Double(percents.count)))
        let clock = ScriptedClock(times)
        let tool = FakeMKVMerge(["A": FakeRun(status: 0, progress: percents)])
        let (_, log) = await run([job], tool, clock: { clock.call() })
        let captions = log.events.compactMap { event -> String? in
            if case let .progress(caption) = event { return caption }
            return nil
        }
        XCTAssertEqual(captions, [
            "About 7 seconds left",
            "About 4 seconds left",
            "About 3 seconds left",
            "About 2 seconds left",
            "About 1 second left",
            "",
        ])
        XCTAssertFalse(captions.dropLast().contains(""))
        XCTAssertEqual(clock.calls, times.count)
    }

    /// Same sample elapsed, wall clocks at least 0.1s apart. Fails if `receive` passes
    /// `Date(timeIntervalSinceReferenceDate: elapsed)` as `now`: both samples would
    /// share one throttle date and the second sentence would be dropped.
    func testSameElapsedPublishesWhenWallClocksDiffer() {
        let origin = Date(timeIntervalSince1970: 1_910_000_000)
        let clock = ScriptedClock([origin, origin.addingTimeInterval(0.1)])
        let log = EventLog()
        let publisher = ETAPublisher(
            finished: [],
            queuedAfterCurrent: 0,
            isCancelled: { false },
            onEvent: { log.append($0) },
            clock: { clock.call() }
        )
        publisher.receive(percent: 11, elapsed: 5)
        publisher.receive(percent: 29, elapsed: 5)
        let captions = log.events.compactMap { event -> String? in
            if case let .progress(caption) = event { return caption }
            return nil
        }
        XCTAssertEqual(captions, ["About 40 seconds left", "About 12 seconds left"])
        XCTAssertEqual(clock.calls, 2)
    }

    /// A burst on one wall-clock instant still drops the middle sentence. 100% hides
    /// immediately. This is the throttle, not the elapsed-as-date bug.
    func testSameWallClockDropsTheMiddleSampleAndOneHundredStillHides() {
        let instant = Date(timeIntervalSince1970: 1_920_000_000)
        let clock = ScriptedClock([
            instant,
            instant,
            instant.addingTimeInterval(0.05),
        ])
        let log = EventLog()
        let publisher = ETAPublisher(
            finished: [],
            queuedAfterCurrent: 0,
            isCancelled: { false },
            onEvent: { log.append($0) },
            clock: { clock.call() }
        )
        publisher.receive(percent: 11, elapsed: 5)
        publisher.receive(percent: 48, elapsed: 6)
        publisher.receive(percent: 100, elapsed: 7)
        let captions = log.events.compactMap { event -> String? in
            if case let .progress(caption) = event { return caption }
            return nil
        }
        XCTAssertEqual(captions, ["About 40 seconds left", ""])
    }

    /// Toggle off: one mux at a time, and the next file's precheck overlaps that mux.
    func testToggleOffPrechecksTheNextFileAndNeverOverlapsMuxes() async throws {
        let jobs = try ["A", "B", "C"].map { try RunFixture.split($0, in: folders) }
        let (summary, log, probe, text) = try await wave(jobs, twoFilesAtATime: false)
        let order = probe.snapshot().order
        XCTAssertEqual(probe.snapshot().maxMux, 1)
        XCTAssertEqual(probe.snapshot().muxStarted, ["A", "B", "C"])
        XCTAssertTrue(probe.snapshot().overlappedPrecheck)
        assertPrecheckFinishedBeforeMux(order, names: ["A", "B", "C"])
        XCTAssertLessThan(order.firstIndex(of: "mux-end A")!, order.firstIndex(of: "mux-start B")!)
        XCTAssertLessThan(order.firstIndex(of: "mux-start B")!, order.firstIndex(of: "precheck-start C")!)
        XCTAssertFalse(order.contains("precheck-start C") && order.firstIndex(of: "precheck-start C")! < order.firstIndex(of: "mux-start B")!)
        XCTAssertEqual(log.statuses["A"], .done(outputPath: jobs[0].outputPath))
        XCTAssertEqual(log.statuses["B"], .done(outputPath: jobs[1].outputPath))
        XCTAssertEqual(log.statuses["C"], .done(outputPath: jobs[2].outputPath))
        XCTAssertFalse(summary.stopped)
        XCTAssertFalse(text.contains("mux workers 2"))
        XCTAssertGreaterThanOrEqual(text.components(separatedBy: "mux workers 1").count - 1, 2)
    }

    /// Toggle on: two muxes may overlap, never three, and a mux waits for its own precheck.
    func testToggleOnOverlapsTwoMuxesAndNeverThree() async throws {
        let jobs = try ["A", "B", "C"].map { try RunFixture.split($0, in: folders) }
        let (summary, log, probe, text) = try await wave(jobs, twoFilesAtATime: true)
        let shot = probe.snapshot()
        XCTAssertEqual(shot.maxMux, 2)
        XCTAssertEqual(shot.muxStarted, ["A", "B", "C"])
        assertPrecheckFinishedBeforeMux(shot.order, names: ["A", "B", "C"])
        XCTAssertLessThan(shot.order.firstIndex(of: "mux-start A")!, shot.order.firstIndex(of: "mux-start B")!)
        XCTAssertLessThan(shot.order.firstIndex(of: "mux-start B")!, shot.order.firstIndex(of: "mux-start C")!)
        XCTAssertTrue(shot.order.contains("mux-end A") || shot.order.contains("mux-end B"))
        let cStart = shot.order.firstIndex(of: "mux-start C")!
        let aEnd = shot.order.firstIndex(of: "mux-end A")!
        let bEnd = shot.order.firstIndex(of: "mux-end B")!
        XCTAssertTrue(cStart > aEnd || cStart > bEnd, "mux 3 starts only after one of the first two finishes")
        XCTAssertEqual(log.statuses["C"], .done(outputPath: jobs[2].outputPath))
        XCTAssertFalse(summary.stopped)
        XCTAssertTrue(text.contains("mux workers 2"))
    }

    /// Two files at a time still reads a hard disk one file at a time.
    func testTwoFilesAtATimeOnHDDReadsOneFile() async throws {
        let jobs = try ["A", "B"].map { try RunFixture.split($0, in: folders) }
        let logs = FileManager.default.temporaryDirectory.appendingPathComponent("mkvforge-hdd-\(UUID().uuidString)")
        DebugLog.shared.reset()
        DebugLog.shared.configure(appName: AppIdentity.name, directory: logs)
        defer {
            DebugLog.shared.reset()
            try? FileManager.default.removeItem(at: logs)
        }
        let hold = MuxHold()
        let probe = WaveProbe()
        let tool = FakeMKVMerge(Dictionary(uniqueKeysWithValues: jobs.map { ($0.baseName, FakeRun(hold: hold)) }))
        tool.probe = probe
        let identifier = ProbingIdentifier(jobs: jobs, probe: probe, afterMux: ["B"])
        let runner = BatchRunner(tool: tool, identifier: identifier, readGate: volumeGate(.hdd))
        tool.runner = runner
        let task = Task {
            await runner.run(jobs, flaggedCount: 0, twoFilesAtATime: true)
        }
        defer { hold.openAll() }
        let first = await probe.waitUntil {
            $0.muxInFlight.contains("A") && $0.precheckDone.contains("B") && !$0.muxStarted.contains("B")
        }
        XCTAssertEqual(first.maxMux, 1, "\(first)")
        XCTAssertFalse(first.muxStarted.contains("B"))
        hold.open("A")
        let second = await probe.waitUntil { $0.muxInFlight.contains("B") && !$0.muxInFlight.contains("A") }
        XCTAssertEqual(second.maxMux, 1, "\(second)")
        hold.openAll()
        _ = await task.value
        let text = DebugLog.shared.recentText()
        XCTAssertTrue(text.contains("read gate volume hdd kind hdd slots 1"))
        XCTAssertTrue(text.contains("mux workers 2"))
    }

    func testAFailedPrecheckSkipsThatMuxAndContinues() async throws {
        for twoAtOnce in [false, true] {
            let jobs = try ["A", "B", "C"].map { try RunFixture.split($0, in: folders) }
            let changed = MediaProbe.readable(MediaInfo(containerType: "Matroska", tracks: [TrackInfo(id: 0, kind: .video)]))
            let tool = FakeMKVMerge(Dictionary(uniqueKeysWithValues: jobs.map { ($0.baseName, FakeRun()) }))
            let probe = WaveProbe()
            tool.probe = probe
            for name in folders.names(in: "Output") {
                try FileManager.default.removeItem(atPath: folders.path("Output/\(name)"))
            }
            let identifier = ProbingIdentifier(jobs: jobs, probe: probe, overrides: [jobs[1].sourcePath: changed], afterMux: [])
            let (_, log) = await run(jobs, tool, identifier: identifier, twoFilesAtATime: twoAtOnce)
            XCTAssertEqual(log.statuses["A"], .done(outputPath: jobs[0].outputPath), "two at once \(twoAtOnce)")
            XCTAssertEqual(log.statuses["B"]?.reasonText, "Changed since the scan. Scan again.")
            XCTAssertEqual(log.statuses["C"], .done(outputPath: jobs[2].outputPath))
            XCTAssertFalse(tool.calls.contains { $0.contains(jobs[1].sourcePath) })
            XCTAssertFalse(probe.snapshot().muxStarted.contains("B"))
            XCTAssertEqual(probe.snapshot().muxStarted, ["A", "C"])
        }
    }

    func testSameOutputPathNeverMuxesTogetherWhenTwoAtOnceIsOn() async throws {
        let first = try RunFixture.split("A", in: folders)
        let source = try folders.touch("Source/B.mkv")
        let second = RunJob(
            mode: .split, baseName: "B", sourcePath: source, outputPath: first.outputPath, sourceInfo: RunFixture.splitInfo
        )
        let hold = MuxHold()
        let probe = WaveProbe()
        let tool = FakeMKVMerge([
            "A": FakeRun(hold: hold),
            "B": FakeRun(hold: hold),
        ])
        tool.probe = probe
        let jobs = [first, second]
        let identifier = ProbingIdentifier(jobs: jobs, probe: probe, afterMux: ["B"])
        let runner = BatchRunner(tool: tool, identifier: identifier, readGate: volumeGate(.ssd))
        tool.runner = runner
        let log = EventLog()
        let task = Task {
            await runner.run(jobs, flaggedCount: 0, twoFilesAtATime: true) { log.append($0) }
        }
        defer { hold.openAll() }
        let waiting = await probe.waitUntil { $0.muxInFlight.contains("A") && $0.precheckDone.contains("B") }
        XCTAssertFalse(waiting.muxStarted.contains("B"), "the later file waits: \(waiting)")
        XCTAssertEqual(waiting.maxMux, 1)
        hold.open("A")
        hold.open("B")
        _ = await task.value
        XCTAssertEqual(probe.snapshot().maxMux, 1)
        XCTAssertEqual(log.statuses["A"], .done(outputPath: first.outputPath))
        XCTAssertNotEqual(log.statuses["B"], .done(outputPath: first.outputPath))
    }

    func testRequestStopLetsTwoMuxesFinishAndDoesNotStartTheNext() async throws {
        let jobs = try ["A", "B", "C"].map { try RunFixture.split($0, in: folders) }
        let hold = MuxHold()
        let probe = WaveProbe()
        let tool = FakeMKVMerge(Dictionary(uniqueKeysWithValues: jobs.map { ($0.baseName, FakeRun(hold: hold)) }))
        tool.probe = probe
        let identifier = ProbingIdentifier(jobs: jobs, probe: probe, afterMux: ["B", "C"])
        let runner = BatchRunner(tool: tool, identifier: identifier, readGate: volumeGate(.ssd))
        tool.runner = runner
        let log = EventLog()
        let task = Task {
            await runner.run(jobs, flaggedCount: 0, twoFilesAtATime: true) { log.append($0) }
        }
        defer { hold.openAll() }
        let waiting = await probe.waitUntil { $0.muxInFlight.contains("A") && $0.muxInFlight.contains("B") }
        XCTAssertEqual(waiting.muxInFlight, ["A", "B"], "\(waiting)")
        runner.requestStop()
        hold.open("A")
        hold.open("B")
        let summary = await task.value
        XCTAssertEqual(log.statuses["A"], .done(outputPath: jobs[0].outputPath))
        XCTAssertEqual(log.statuses["B"], .done(outputPath: jobs[1].outputPath))
        XCTAssertEqual(log.statuses["C"], .notRun)
        XCTAssertEqual(tool.calls.count, 2)
        XCTAssertTrue(summary.stopped)
    }

    func testImmediateStopKillsTwoMuxesDeletesTempsAndLeavesRowsNotRun() async throws {
        let jobs = try ["A", "B", "C"].map { try RunFixture.split($0, in: folders) }
        let hold = MuxHold()
        let probe = WaveProbe()
        let tool = FakeMKVMerge(Dictionary(uniqueKeysWithValues: jobs.map { ($0.baseName, FakeRun(hold: hold)) }))
        tool.probe = probe
        let identifier = ProbingIdentifier(jobs: jobs, probe: probe, afterMux: ["B", "C"])
        let runner = BatchRunner(tool: tool, identifier: identifier, readGate: volumeGate(.ssd))
        tool.runner = runner
        let log = EventLog()
        let task = Task {
            await runner.run(jobs, flaggedCount: 0, twoFilesAtATime: true) { log.append($0) }
        }
        let waiting = await probe.waitUntil { $0.muxInFlight.contains("A") && $0.muxInFlight.contains("B") }
        XCTAssertEqual(waiting.maxMux, 2, "\(waiting)")
        let partials = jobs.prefix(2).map { ($0.tempPath as NSString).lastPathComponent }.sorted()
        XCTAssertEqual(folders.names(in: "Output"), partials, "both muxes are held with a partial on disk")
        runner.requestImmediateStop()
        task.cancel()
        let summary = await task.value
        XCTAssertEqual(log.statuses["A"], .notRun)
        XCTAssertEqual(log.statuses["B"], .notRun)
        XCTAssertEqual(log.statuses["C"], .notRun)
        XCTAssertEqual(folders.names(in: "Output"), [], "both temps are deleted")
        XCTAssertTrue(summary.stopped)
        hold.openAll()
    }

    /// Drives a three-file wave to completion, releasing each mux once the overlap checks have passed.
    private func wave(_ jobs: [RunJob], twoFilesAtATime: Bool) async throws -> (BatchSummary, EventLog, WaveProbe, String) {
        let logs = FileManager.default.temporaryDirectory.appendingPathComponent("mkvforge-wave-\(UUID().uuidString)")
        DebugLog.shared.reset()
        DebugLog.shared.configure(appName: AppIdentity.name, directory: logs)
        defer {
            DebugLog.shared.reset()
            try? FileManager.default.removeItem(at: logs)
        }
        let hold = MuxHold()
        let probe = WaveProbe()
        let tool = FakeMKVMerge(Dictionary(uniqueKeysWithValues: jobs.map { ($0.baseName, FakeRun(hold: hold)) }))
        tool.probe = probe
        let identifier = ProbingIdentifier(jobs: jobs, probe: probe, afterMux: Set(jobs.dropFirst().map(\.baseName)))
        let runner = BatchRunner(tool: tool, identifier: identifier, readGate: volumeGate(.ssd))
        tool.runner = runner
        let log = EventLog()
        let task = Task {
            await runner.run(jobs, flaggedCount: 0, twoFilesAtATime: twoFilesAtATime) { log.append($0) }
        }
        if twoFilesAtATime {
            // B's mux starts as soon as its precheck passes, while A is still held.
            // That overlap is the stable state. C stays prechecked and not muxing.
            let both = await probe.waitUntil {
                $0.muxInFlight.contains("A") && $0.muxInFlight.contains("B")
                    && $0.precheckDone.contains("C") && !$0.muxStarted.contains("C")
            }
            XCTAssertEqual(both.muxStarted, ["A", "B"], "mux 3 waits for a free worker: \(both)")
            XCTAssertEqual(both.maxMux, 2, "\(both)")
            hold.open("A")
            let third = await probe.waitUntil { $0.muxInFlight.contains("C") && !$0.muxInFlight.contains("A") }
            XCTAssertLessThanOrEqual(third.maxMux, 2, "\(third)")
        } else {
            // Cap 1: B stays prechecked, and C is not touched, until A is released.
            let first = await probe.waitUntil {
                $0.muxInFlight.contains("A") && $0.precheckDone.contains("B") && !$0.precheckStarted.contains("C")
            }
            XCTAssertFalse(first.muxStarted.contains("B"), "mux 2 waits for mux 1: \(first)")
            XCTAssertEqual(first.maxMux, 1, "\(first)")
            hold.open("A")
            let second = await probe.waitUntil {
                $0.muxInFlight.contains("B") && $0.precheckDone.contains("C") && !$0.muxInFlight.contains("A")
            }
            XCTAssertFalse(second.muxStarted.contains("C"), "\(second)")
            XCTAssertEqual(second.maxMux, 1, "\(second)")
        }
        hold.openAll()
        let summary = await task.value
        return (summary, log, probe, DebugLog.shared.recentText())
    }

    private func volumeGate(_ kind: VolumeKind) -> VolumeReadGate {
        VolumeReadGate(classifier: MapVolumeClassifier(entries: [
            .init(prefix: "/", identity: VolumeIdentity(key: kind.rawValue, kind: kind))
        ]))
    }

    private func assertPrecheckFinishedBeforeMux(_ order: [String], names: [String], file: StaticString = #filePath, line: UInt = #line) {
        for name in names {
            guard let precheck = order.firstIndex(of: "precheck-end \(name)"),
                  let mux = order.firstIndex(of: "mux-start \(name)") else {
                XCTFail("missing precheck or mux for \(name) in \(order)", file: file, line: line)
                continue
            }
            XCTAssertLessThan(precheck, mux, file: file, line: line)
        }
    }
}

/// Records precheck timing around the scripted identifier.
final class ProbingIdentifier: TrackIdentifying, @unchecked Sendable {
    private let inner: FakeIdentifier
    private let probe: WaveProbe
    private let names: [String: String]
    private let afterMux: Set<String>

    init(jobs: [RunJob], probe: WaveProbe, overrides: [String: MediaProbe] = [:], afterMux: Set<String>) {
        inner = RunFixture.identifier(for: jobs, overrides: overrides)
        self.probe = probe
        var names: [String: String] = [:]
        for job in jobs {
            names[job.sourcePath] = job.baseName
            if let mka = job.mkaPath { names[mka] = job.baseName }
        }
        self.names = names
        self.afterMux = afterMux
    }

    func identify(_ path: String) async throws -> MediaProbe {
        let name = names[path] ?? (path as NSString).lastPathComponent
        if afterMux.contains(name) {
            let deadline = Date().addingTimeInterval(3)
            while probe.snapshot().muxInFlight.isEmpty, Date() < deadline {
                try await Task.sleep(nanoseconds: 5_000_000)
            }
        }
        probe.precheckStart(name)
        defer { probe.precheckEnd(name) }
        return try await inner.identify(path)
    }
}

private final class ScriptedClock: @unchecked Sendable {
    private let lock = NSLock()
    private let dates: [Date]
    private var index = 0

    init(_ dates: [Date]) {
        self.dates = dates
    }

    func call() -> Date {
        lock.lock()
        defer { lock.unlock() }
        precondition(index < dates.count, "scripted clock ran out of dates")
        let date = dates[index]
        index += 1
        return date
    }

    var calls: Int {
        lock.lock()
        defer { lock.unlock() }
        return index
    }
}
