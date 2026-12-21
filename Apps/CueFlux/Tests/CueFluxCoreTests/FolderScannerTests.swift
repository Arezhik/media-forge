import XCTest
@testable import CueFluxCore

final class FolderScannerTests: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("cueflux-scan-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let root {
            try? FileManager.default.removeItem(at: root)
        }
    }

    func testRecursiveScanSkipsHiddenOriginalsAndPackages() async throws {
        try touch("Movie.MKV")
        try touch("notes.txt")
        try touch("Season/Episode.mkv")
        try touch(".hidden/secret.mkv")
        try touch(".hidden.mkv")
        try touch("Originals/old.mkv")
        try touch("Season/originals/nested.mkv")
        try touch("Player.app/Contents/inside.mkv")

        let names = try await scannedNames(childFolders: true)
        XCTAssertEqual(names, ["Episode.mkv", "Movie.MKV"])
        let files = try await scan(childFolders: true)
        let episode = try XCTUnwrap(files.first { $0.name == "Episode.mkv" })
        XCTAssertEqual(episode.relativeFolder, "Season")
        let movie = try XCTUnwrap(files.first { $0.name == "Movie.MKV" })
        XCTAssertEqual(movie.relativeFolder, root.lastPathComponent)
    }

    func testScanRemovesStaleCueFluxWorkFilesOnly() async throws {
        let id = "A1B2C3D4-E5F6-7890-ABCD-EF1234567890"
        try touch(".cueflux-\(id).in.mkv")
        try touch(".cueflux-\(id).cueflux-tmp.mkv")
        try touch("Season/.cueflux-\(id).in.mkv")
        try touch(".hidden.mkv")
        try touch(".cueflux-not-a-uuid.in.mkv")
        try touch(".Show.mkv.cueflux-tmp.mkv")
        try touch("Movie.mkv")
        _ = try await scan(childFolders: true)
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent(".cueflux-\(id).in.mkv").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent(".cueflux-\(id).cueflux-tmp.mkv").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent("Season/.cueflux-\(id).in.mkv").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: root.appendingPathComponent(".hidden.mkv").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: root.appendingPathComponent(".cueflux-not-a-uuid.in.mkv").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: root.appendingPathComponent(".Show.mkv.cueflux-tmp.mkv").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: root.appendingPathComponent("Movie.mkv").path))
    }

    func testNonRecursiveScanStaysAtTheTop() async throws {
        try touch("Top.mkv")
        try touch("Season/Episode.mkv")
        let names = try await scannedNames(childFolders: false)
        XCTAssertEqual(names, ["Top.mkv"])
    }

    func testCancellationStopsTheScan() async throws {
        try touch("A.mkv")
        try touch("B.mkv")
        let probe = ScanProbe()
        let scanner = FolderScanner(scheduler: HangingScheduler(probe: probe))
        let stream = scanner.scan(folder: root, scanChildFolders: true)
        let task = Task {
            var count = 0
            for try await event in stream {
                try Task.checkCancellation()
                if case .file = event { count += 1 }
            }
            try Task.checkCancellation()
            return count
        }
        try await waitUntilStarted(probe)
        task.cancel()
        do {
            let count = try await task.value
            XCTFail("Expected cancellation, files=\(count) started=\(probe.started)")
        } catch is CancellationError {
            XCTAssertGreaterThan(probe.started, 0)
        }
    }

    private func waitUntilStarted(_ probe: ScanProbe) async throws {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: .seconds(2))
        while probe.started == 0 {
            if clock.now > deadline { XCTFail("Scan never started a read"); return }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
    }

    func testProgressReportsCheckingCount() async throws {
        try touch("A.mkv")
        try touch("B.mkv")
        let events = try await events(childFolders: false)
        let progress = events.compactMap { event -> (Int, Int)? in
            if case let .progress(checked, total) = event { return (checked, total) }
            return nil
        }
        XCTAssertEqual(progress.first?.1, 2)
        XCTAssertTrue(events.contains { if case .counting = $0 { return true }; return false })
        XCTAssertEqual(ScanProgressText.checking(1, of: 2), "Checking 1 of 2")
        XCTAssertEqual(ScanProgressText.counting, "Counting files…")
    }

    private func scannedNames(childFolders: Bool) async throws -> [String] {
        try await scan(childFolders: childFolders).map(\.name).sorted()
    }

    private func scan(childFolders: Bool) async throws -> [ScannedFile] {
        try await events(childFolders: childFolders).compactMap { event in
            if case let .file(file) = event { return file }
            return nil
        }
    }

    private func events(childFolders: Bool) async throws -> [FolderScanEvent] {
        let scanner = FolderScanner(scheduler: ImmediateScheduler())
        var collected: [FolderScanEvent] = []
        for try await event in scanner.scan(folder: root, scanChildFolders: childFolders) {
            collected.append(event)
        }
        return collected
    }

    private func touch(_ relative: String) throws {
        let url = root.appendingPathComponent(relative)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data([0x00]).write(to: url)
    }
}

private struct ImmediateScheduler: CuesReadScheduling {
    func inspect(_ url: URL) async -> CuesInspection {
        CuesInspection(status: .missing)
    }
}

private final class ScanProbe: @unchecked Sendable {
    private let lock = NSLock()
    private var startedCount = 0
    private var finishedCount = 0

    var started: Int {
        lock.lock()
        defer { lock.unlock() }
        return startedCount
    }

    var finished: Int {
        lock.lock()
        defer { lock.unlock() }
        return finishedCount
    }

    func didStart() {
        lock.lock()
        startedCount += 1
        lock.unlock()
    }

    func didFinish() {
        lock.lock()
        finishedCount += 1
        lock.unlock()
    }
}

private struct HangingScheduler: CuesReadScheduling {
    var probe: ScanProbe

    func inspect(_ url: URL) async -> CuesInspection {
        probe.didStart()
        defer { probe.didFinish() }
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: .seconds(5))
        while clock.now < deadline {
            if Task.isCancelled { return CuesInspection(status: .missing) }
            do {
                try await Task.sleep(nanoseconds: 20_000_000)
            } catch {
                return CuesInspection(status: .missing)
            }
        }
        return CuesInspection(status: .missing)
    }
}
