import XCTest
@testable import CueFluxMojaveCore

final class SystemTelemetryTests: XCTestCase {
    private var directory: URL?

    override func tearDown() {
        DebugLog.shared.reset()
        DiagnosticsActivityMemory.shared.set("")
        if let directory {
            try? FileManager.default.removeItem(at: directory)
        }
        directory = nil
        super.tearDown()
    }

    func testFormatterPrintsMemoryDiskFreeSpaceAndUnavailable() {
        let reading = TelemetryReading(
            residentBytes: 128 * 1_048_576,
            footprintBytes: nil,
            bytesRead: 2 * 1_048_576,
            bytesWritten: nil,
            volumes: [TelemetryVolumeReading(name: "Media", freeBytes: 10 * 1_048_576, mounted: true)]
        )
        XCTAssertEqual(
            TelemetryLine.sample(reading),
            "Telemetry resident 128.0 MB, footprint unavailable, read 2.0 MB, wrote unavailable, Media free 10.0 MB mounted"
        )
        XCTAssertEqual(TelemetryLine.megabytes(nil), "unavailable")
    }

    func testSampleRecordsWhileMainIsBlocked() throws {
        try configureLog()
        let telemetry = SystemTelemetry()
        let queue = DispatchQueue(label: "cueflux.telemetry.test")
        let hit = SignalBox()
        let probes = TelemetryProbes {
            hit.signal()
            return TelemetryReading(
                residentBytes: 5 * 1_048_576,
                footprintBytes: 6 * 1_048_576,
                bytesRead: 7 * 1_048_576,
                bytesWritten: 8 * 1_048_576,
                volumes: [TelemetryVolumeReading(name: "Media", freeBytes: nil, mounted: false)]
            )
        }
        let finished = SignalBox()
        let saw = FlagBox()
        DispatchQueue.global(qos: .userInitiated).async {
            telemetry.start(queue: queue, interval: 30, probes: probes) { message, _ in
                DebugLog.shared.record(.lifecycle, message)
            }
            let recorded = hit.wait(seconds: 2)
            let text = DebugLog.shared.recentText()
            telemetry.stop()
            saw.set(
                recorded
                    && text.contains("resident 5.0 MB")
                    && text.contains("footprint 6.0 MB")
                    && text.contains("read 7.0 MB")
                    && text.contains("wrote 8.0 MB")
                    && text.contains("Media free unavailable unmounted")
                    && text.contains("Volume Media no longer reachable")
            )
            finished.signal()
        }
        XCTAssertTrue(finished.wait(seconds: 4))
        XCTAssertTrue(saw.get())
    }

    func testSleepWakeAndVolumeUnmountLines() throws {
        try configureLog()
        let telemetry = SystemTelemetry()
        telemetry.noteGoingToSleep()
        telemetry.noteWoke()
        telemetry.noteScreenSleep()
        telemetry.noteScreenWake()
        telemetry.noteVolumeUnmounted("Backup")
        let text = DebugLog.shared.recentText()
        XCTAssertTrue(text.contains(TelemetryLine.goingToSleep))
        XCTAssertTrue(text.contains(TelemetryLine.woke))
        XCTAssertTrue(text.contains(TelemetryLine.screenSleep))
        XCTAssertTrue(text.contains(TelemetryLine.screenWake))
        XCTAssertTrue(text.contains(TelemetryLine.volumeUnmounted("Backup")))
    }

    func testTrackedVolumeUnreachableLogsOnce() throws {
        try configureLog()
        let telemetry = SystemTelemetry()
        telemetry.setTrackedVolumes([TelemetryVolumeRef(name: "Media", path: "/Volumes/Media")])
        telemetry.noteVolumeUnmounted("Media")
        telemetry.noteVolumeUnmounted("Media")
        let text = DebugLog.shared.recentText()
        XCTAssertEqual(count(of: "Volume unmounted Media", in: text), 2)
        XCTAssertEqual(count(of: "Volume Media no longer reachable", in: text), 1)
    }

    func testMemoryPressureLogsWhenTheLevelChanges() throws {
        try configureLog()
        let telemetry = SystemTelemetry()
        telemetry.noteMemoryPressure("warning")
        telemetry.noteMemoryPressure("warning")
        telemetry.noteMemoryPressure("critical")
        telemetry.noteMemoryPressureUnavailable()
        telemetry.noteMemoryPressureUnavailable()
        let text = DebugLog.shared.recentText()
        XCTAssertEqual(count(of: "Memory pressure warning", in: text), 1)
        XCTAssertEqual(count(of: "Memory pressure critical", in: text), 1)
        XCTAssertEqual(count(of: TelemetryLine.memoryPressureUnavailable, in: text), 1)
    }

    func testHangLinePrefersMemoryWhenMarkerSaysIdle() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("mj-hang-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let paths = DiagnosticsPaths(folder: folder)
        let snapshot = RunSnapshot(
            launch: "A",
            appVersion: "1.6.2",
            appBuild: "12",
            processID: 7,
            launched: Date(timeIntervalSince1970: 0),
            written: Date(timeIntervalSince1970: 3),
            activity: "idle"
        )
        XCTAssertTrue(ExitMarker.write(snapshot, to: paths))
        DiagnosticsActivityMemory.shared.set("optimizing 3 of 10")
        let marker = ExitMarker.read(paths.marker)?.activity
        XCTAssertEqual(marker, "idle")
        let activity = HangActivity.choose(memory: DiagnosticsActivityMemory.shared.current(), marker: marker)
        XCTAssertEqual(activity, "optimizing 3 of 10")
        XCTAssertEqual(
            HangActivity.unresponsive(seconds: 20, activity: activity),
            "Main queue unresponsive 20 s; activity: optimizing 3 of 10"
        )
        XCTAssertEqual(HangActivity.choose(memory: "", marker: "idle"), "idle")
    }

    func testHeartbeatAddsMemoryAndKeepsLoggingOffMain() throws {
        try configureLog()
        let tally = RunEventTally()
        let line = tally.heartbeat(mainLag: 1.25, memory: "resident 4.0 MB, footprint 5.0 MB")
        XCTAssertEqual(
            line,
            "Heartbeat: emitted 0, applied 0, refreshes 0, since mkclean tick none, main lag 1.25 s, memory resident 4.0 MB, footprint 5.0 MB"
        )
        let pump = HeartbeatPump()
        let finished = SignalBox()
        let saw = FlagBox()
        DispatchQueue.global(qos: .userInitiated).async {
            pump.start(every: 0.05) { "Heartbeat off main resident 4.0 MB" }
            let deadline = Date().addingTimeInterval(1.5)
            var found = false
            while Date() < deadline {
                if DebugLog.shared.recentText().contains("Heartbeat off main resident 4.0 MB") {
                    found = true
                    break
                }
                Thread.sleep(forTimeInterval: 0.02)
            }
            pump.stop()
            saw.set(found)
            finished.signal()
        }
        XCTAssertTrue(finished.wait(seconds: 3))
        XCTAssertTrue(saw.get())
    }

    func testFailedFileLogsItsReasonOnTheRunnerThread() throws {
        let box = FailureThreadBox()
        try configureLog(mirror: { line in
            if line.message.contains("failed (") {
                box.store(main: Thread.isMainThread, message: line.message)
            }
        })
        let name = "CueFluxTelemetryMissing.mkv"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        let file = ScannedFile(url: url, name: name, relativeFolder: "Movies", size: 10, status: .end)
        let environment = OptimizeEnvironment(
            freeBytes: { _ in Int64.max },
            hasTrash: { _ in false },
            trash: { _ in throw VolumeTrashError.noTrash },
            volumeName: { _ in "Media" },
            now: { Date() }
        )
        let runner = OptimizeRunner(mkclean: QuietMkclean(), environment: environment)
        let done = expectation(description: "failed file finished")
        runner.run(files: [file], originals: .folder) { event in
            if case .finished = event {
                done.fulfill()
            }
        }
        wait(for: [done], timeout: 10)
        let snap = box.snapshot()
        XCTAssertEqual(snap.main, false)
        XCTAssertEqual(snap.message, OptimizeFailureNote.message(fileName: name, tag: OptimizeFailureTag.share))
    }

    private func configureLog(mirror: (@Sendable (DebugLogLine) -> Void)? = nil) throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("mj-telemetry-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        directory = folder
        DebugLog.shared.reset()
        DebugLog.shared.configure(
            appName: "CueFlux",
            directory: folder,
            homeDirectory: "/Users/ada",
            timeZone: TimeZone(secondsFromGMT: 0),
            mirror: mirror
        )
    }

    private func count(of needle: String, in text: String) -> Int {
        text.components(separatedBy: needle).count - 1
    }
}

private final class SignalBox: @unchecked Sendable {
    private let semaphore = DispatchSemaphore(value: 0)

    func signal() {
        semaphore.signal()
    }

    func wait(seconds: TimeInterval) -> Bool {
        // `.now() + TimeInterval` returns at once on this Swift, so poll until the deadline.
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline {
            if semaphore.wait(timeout: .now()) == .success {
                return true
            }
            Thread.sleep(forTimeInterval: 0.02)
        }
        return semaphore.wait(timeout: .now()) == .success
    }
}

private final class FlagBox: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false

    func set(_ value: Bool) {
        lock.lock()
        self.value = value
        lock.unlock()
    }

    func get() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return value
    }
}

private final class FailureThreadBox: @unchecked Sendable {
    private let lock = NSLock()
    private var main: Bool?
    private var message = ""

    func store(main: Bool, message: String) {
        lock.lock()
        self.main = main
        self.message = message
        lock.unlock()
    }

    func snapshot() -> (main: Bool?, message: String) {
        lock.lock()
        defer { lock.unlock() }
        return (main, message)
    }
}

private struct QuietMkclean: MkcleanRunning {
    func run(
        input: URL,
        output: URL,
        onProgress: @escaping @Sendable (OptimizeProgress) -> Void
    ) throws -> MkcleanRunResult {
        _ = input
        _ = output
        _ = onProgress
        return MkcleanRunResult(status: 0, arguments: [])
    }
}
