import XCTest
@testable import CueFluxMojaveCore
import Foundation

final class FolderScannerCacheTests: XCTestCase {
    private var root: URL?

    override func tearDown() {
        if let root {
            try? FileManager.default.removeItem(at: root)
        }
        root = nil
        super.tearDown()
    }

    func testSecondScanHitsCacheAndSkipsHiddenAndOriginals() throws {
        let folder = try makeSampleFolder()
        let scheduler = CountingScheduler(status: .end)
        let cache = ScanCache(fileURL: nil)
        let scanner = FolderScanner(scheduler: scheduler, cache: cache)

        let first = try runScan(scanner, folder: folder)
        XCTAssertEqual(scheduler.inspectCount, 3)
        XCTAssertEqual(cache.misses, 3)
        XCTAssertEqual(cache.hits, 0)
        XCTAssertEqual(Set(files(in: first).map(\.name)), ["a.mkv", "b.mkv", "c.mkv"])

        scheduler.resetCount()
        let second = try runScan(scanner, folder: folder)
        let secondFiles = files(in: second)
        XCTAssertEqual(scheduler.inspectCount, 0)
        XCTAssertEqual(secondFiles.count, 3)
        XCTAssertTrue(secondFiles.allSatisfy { $0.status == .end })
        XCTAssertEqual(cache.hits, 3)
        XCTAssertEqual(cache.misses, 3)
    }

    func testSizeChangeReinspectsOnlyThatFile() throws {
        let folder = try makeSampleFolder()
        let scheduler = CountingScheduler(status: .end)
        let cache = ScanCache(fileURL: nil)
        let scanner = FolderScanner(scheduler: scheduler, cache: cache)
        _ = try runScan(scanner, folder: folder)
        XCTAssertEqual(scheduler.inspectCount, 3)

        let target = folder.appendingPathComponent("a.mkv")
        var bytes = try Data(contentsOf: target)
        bytes.append(contentsOf: [0xAB, 0xCD])
        try bytes.write(to: target)

        scheduler.resetCount()
        let again = try runScan(scanner, folder: folder)
        XCTAssertEqual(scheduler.inspectCount, 1)
        XCTAssertEqual(files(in: again).count, 3)
        XCTAssertTrue(files(in: again).allSatisfy { $0.status == .end })
    }

    func testModificationDateChangeReinspectsOnlyThatFile() throws {
        let folder = try makeSampleFolder()
        let scheduler = CountingScheduler(status: .end)
        let cache = ScanCache(fileURL: nil)
        let scanner = FolderScanner(scheduler: scheduler, cache: cache)
        _ = try runScan(scanner, folder: folder)

        let target = folder.appendingPathComponent("b.mkv")
        let before = try FileManager.default.attributesOfItem(atPath: target.path)
        let sizeBefore = (before[.size] as? NSNumber)?.int64Value
        try FileManager.default.setAttributes(
            [.modificationDate: Date(timeIntervalSince1970: 1_650_000_000)],
            ofItemAtPath: target.path
        )
        let after = try FileManager.default.attributesOfItem(atPath: target.path)
        let sizeAfter = (after[.size] as? NSNumber)?.int64Value
        XCTAssertEqual(sizeBefore, sizeAfter)

        scheduler.resetCount()
        let again = try runScan(scanner, folder: folder)
        XCTAssertEqual(scheduler.inspectCount, 1)
        XCTAssertEqual(files(in: again).count, 3)
    }

    func testUnreadableIsReinspectedAndNotCached() throws {
        let folder = try makeSampleFolder()
        let scheduler = CountingScheduler(status: .unreadable(.ioError))
        let cache = ScanCache(fileURL: nil)
        let scanner = FolderScanner(scheduler: scheduler, cache: cache)

        let first = try runScan(scanner, folder: folder)
        XCTAssertEqual(scheduler.inspectCount, 3)
        XCTAssertEqual(cache.count, 0)
        XCTAssertEqual(cache.hits, 0)
        XCTAssertTrue(files(in: first).allSatisfy { $0.status == .unreadable(.ioError) })

        scheduler.resetCount()
        let second = try runScan(scanner, folder: folder)
        XCTAssertEqual(scheduler.inspectCount, 3)
        XCTAssertEqual(cache.count, 0)
        XCTAssertEqual(cache.hits, 0)
        XCTAssertEqual(files(in: second).count, 3)
        XCTAssertTrue(files(in: second).allSatisfy { $0.status == .unreadable(.ioError) })
    }

    func testNilCacheInspectsEveryScan() throws {
        let folder = try makeSampleFolder()
        let scheduler = CountingScheduler(status: .end)
        let scanner = FolderScanner(scheduler: scheduler, cache: nil)

        let first = try runScan(scanner, folder: folder)
        XCTAssertEqual(scheduler.inspectCount, 3)
        XCTAssertEqual(Set(files(in: first).map(\.name)), ["a.mkv", "b.mkv", "c.mkv"])
        XCTAssertTrue(files(in: first).allSatisfy { $0.status == .end })

        let second = try runScan(scanner, folder: folder)
        XCTAssertEqual(scheduler.inspectCount, 6)
        XCTAssertEqual(files(in: second).count, 3)
        XCTAssertTrue(files(in: second).allSatisfy { $0.status == .end })
    }

    private func makeSampleFolder() throws -> URL {
        let folder = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent("cueflux-cache-scan-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        root = folder
        try Data([0x01]).write(to: folder.appendingPathComponent("a.mkv"))
        try Data([0x02, 0x02]).write(to: folder.appendingPathComponent("b.mkv"))
        try Data([0x03, 0x03, 0x03]).write(to: folder.appendingPathComponent("c.mkv"))
        try Data([0x04]).write(to: folder.appendingPathComponent(".hid.mkv"))
        let originals = folder.appendingPathComponent("Originals", isDirectory: true)
        try FileManager.default.createDirectory(at: originals, withIntermediateDirectories: true)
        try Data([0x05]).write(to: originals.appendingPathComponent("old.mkv"))
        return folder
    }

    private func runScan(_ scanner: FolderScanner, folder: URL) throws -> [FolderScanEvent] {
        let box = ScanEventBox()
        let finished = expectation(description: "scan finished")
        scanner.scan(
            folder: folder,
            scanChildFolders: true,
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

    private func files(in events: [FolderScanEvent]) -> [ScannedFile] {
        events.compactMap { event in
            if case let .file(file) = event { return file }
            return nil
        }
    }
}

private final class CountingScheduler: CuesReadScheduling, @unchecked Sendable {
    private let lock = NSLock()
    private var inspections = 0
    private let status: CuesStatus

    init(status: CuesStatus) {
        self.status = status
    }

    var inspectCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return inspections
    }

    func resetCount() {
        lock.lock()
        inspections = 0
        lock.unlock()
    }

    func inspect(_ url: URL, completion: @escaping @Sendable (CuesInspection) -> Void) {
        lock.lock()
        inspections += 1
        let status = self.status
        lock.unlock()
        completion(CuesInspection(status: status))
    }
}

private final class ScanEventBox: @unchecked Sendable {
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
