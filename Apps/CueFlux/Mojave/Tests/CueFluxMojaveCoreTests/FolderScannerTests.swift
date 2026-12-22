import XCTest
@testable import CueFluxMojaveCore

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

    func testRecursiveScanSkipsHiddenOriginalsAndPackages() throws {
        try touch("Movie.MKV")
        try touch("notes.txt")
        try touch("Season/Episode.mkv")
        try touch(".hidden/secret.mkv")
        try touch(".hidden.mkv")
        try touch("Originals/old.mkv")
        try touch("Season/originals/nested.mkv")
        try touch("Player.app/Contents/inside.mkv")

        let names = try scannedNames(childFolders: true)
        XCTAssertEqual(names, ["Episode.mkv", "Movie.MKV"])
        let files = try scan(childFolders: true)
        let episode = try XCTUnwrap(files.first { $0.name == "Episode.mkv" })
        XCTAssertEqual(episode.relativeFolder, "Season")
        let movie = try XCTUnwrap(files.first { $0.name == "Movie.MKV" })
        XCTAssertEqual(movie.relativeFolder, root.lastPathComponent)
    }

    func testNonRecursiveScanStaysAtTheTop() throws {
        try touch("Top.mkv")
        try touch("Season/Episode.mkv")
        let names = try scannedNames(childFolders: false)
        XCTAssertEqual(names, ["Top.mkv"])
    }

    func testCancellationStopsTheScan() throws {
        try touch("A.mkv")
        try touch("B.mkv")
        let probe = ScanProbe()
        let scheduler = HangingScheduler(probe: probe)
        let scanner = FolderScanner(scheduler: scheduler)
        let box = EventBox()
        let finished = expectation(description: "scan finished")
        let handle = scanner.scan(
            folder: root,
            scanChildFolders: true,
            onEvent: { event in
                box.append(event)
            },
            onFinish: { error in
                box.setFinish(error)
                finished.fulfill()
            }
        )
        XCTAssertEqual(probe.startedGate.wait(timeout: .now() + 2), .success)
        handle.cancel()
        scheduler.release()
        wait(for: [finished], timeout: 10)
        let files = box.snapshot().events.compactMap { event -> ScannedFile? in
            if case let .file(file) = event { return file }
            return nil
        }
        XCTAssertGreaterThan(probe.started, 0)
        XCTAssertLessThan(files.count, 2)
    }

    func testProgressReportsCheckingCount() throws {
        try touch("A.mkv")
        try touch("B.mkv")
        let events = try events(childFolders: false)
        let progress = events.compactMap { event -> (Int, Int)? in
            if case let .progress(checked, total) = event { return (checked, total) }
            return nil
        }
        XCTAssertEqual(progress.first?.1, 2)
        XCTAssertTrue(events.contains { if case .counting = $0 { return true }; return false })
        XCTAssertEqual(ScanProgressText.checking(1, of: 2), "Checking 1 of 2")
        XCTAssertEqual(ScanProgressText.counting, "Counting files…")
    }

    private func scannedNames(childFolders: Bool) throws -> [String] {
        try scan(childFolders: childFolders).map(\.name).sorted()
    }

    private func scan(childFolders: Bool) throws -> [ScannedFile] {
        try events(childFolders: childFolders).compactMap { event in
            if case let .file(file) = event { return file }
            return nil
        }
    }

    private func events(childFolders: Bool) throws -> [FolderScanEvent] {
        let scanner = FolderScanner(scheduler: ImmediateScheduler())
        let box = EventBox()
        let finished = expectation(description: "scan finished")
        scanner.scan(
            folder: root,
            scanChildFolders: childFolders,
            onEvent: { event in
                box.append(event)
            },
            onFinish: { error in
                box.setFinish(error)
                finished.fulfill()
            }
        )
        wait(for: [finished], timeout: 10)
        let snapshot = box.snapshot()
        if let error = snapshot.error {
            throw error
        }
        return snapshot.events
    }

    private func touch(_ relative: String) throws {
        let url = root.appendingPathComponent(relative)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data([0x00]).write(to: url)
    }
}

private final class EventBox: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: [FolderScanEvent] = []
    private var finishError: Error?

    func append(_ event: FolderScanEvent) {
        lock.lock()
        stored.append(event)
        lock.unlock()
    }

    func setFinish(_ error: Error?) {
        lock.lock()
        finishError = error
        lock.unlock()
    }

    func snapshot() -> (events: [FolderScanEvent], error: Error?) {
        lock.lock()
        defer { lock.unlock() }
        return (stored, finishError)
    }
}

private struct ImmediateScheduler: CuesReadScheduling {
    func inspect(_ url: URL, completion: @escaping @Sendable (CuesInspection) -> Void) {
        completion(CuesInspection(status: .missing))
    }
}

private final class ScanProbe: @unchecked Sendable {
    private let lock = NSLock()
    private var startedCount = 0
    let startedGate = DispatchSemaphore(value: 0)

    var started: Int {
        lock.lock()
        defer { lock.unlock() }
        return startedCount
    }

    func didStart() {
        lock.lock()
        startedCount += 1
        lock.unlock()
        startedGate.signal()
    }
}

private final class HangingScheduler: CuesReadScheduling, @unchecked Sendable {
    let probe: ScanProbe
    private let lock = NSLock()
    private var pending: [@Sendable (CuesInspection) -> Void] = []
    private var released = false

    init(probe: ScanProbe) {
        self.probe = probe
    }

    func inspect(_ url: URL, completion: @escaping @Sendable (CuesInspection) -> Void) {
        probe.didStart()
        lock.lock()
        if released {
            lock.unlock()
            completion(CuesInspection(status: .missing))
            return
        }
        pending.append(completion)
        lock.unlock()
    }

    func release() {
        lock.lock()
        released = true
        let completions = pending
        pending.removeAll()
        lock.unlock()
        for completion in completions {
            completion(CuesInspection(status: .missing))
        }
    }
}
