import Foundation
import XCTest
@testable import CueFluxCore

final class FolderScannerCacheTests: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("cueflux-cache-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let root {
            try? FileManager.default.removeItem(at: root)
        }
        root = nil
    }

    func testFirstScanMissesAndInspectsEachFile() async throws {
        try makeFixtures()
        let scheduler = CountingScheduler(status: .end)
        let cache = ScanCache(fileURL: nil)
        let scanner = FolderScanner(scheduler: scheduler, cache: cache)
        let files = try await fileEvents(scanner)
        XCTAssertEqual(files.map(\.name).sorted(), ["One.mkv", "Three.mkv", "Two.mkv"])
        XCTAssertEqual(scheduler.inspectCount, 3)
        XCTAssertEqual(cache.misses, 3)
    }

    func testSecondScanUsesCache() async throws {
        try makeFixtures()
        let scheduler = CountingScheduler(status: .end)
        let cache = ScanCache(fileURL: nil)
        let scanner = FolderScanner(scheduler: scheduler, cache: cache)
        _ = try await fileEvents(scanner)
        XCTAssertEqual(scheduler.inspectCount, 3)
        XCTAssertEqual(cache.misses, 3)
        let second = try await fileEvents(scanner)
        XCTAssertEqual(scheduler.inspectCount, 3)
        XCTAssertEqual(second.count, 3)
        XCTAssertTrue(second.allSatisfy { isEnd($0.status) })
        XCTAssertEqual(cache.hits, 3)
    }

    func testSizeChangeReinspectsThatFile() async throws {
        let urls = try makeFixtures()
        let scheduler = CountingScheduler(status: .end)
        let cache = ScanCache(fileURL: nil)
        let scanner = FolderScanner(scheduler: scheduler, cache: cache)
        _ = try await fileEvents(scanner)
        let url = try XCTUnwrap(urls.first)
        let existing = try Data(contentsOf: url)
        try (existing + Data([0xFF])).write(to: url)
        _ = try await fileEvents(scanner)
        XCTAssertEqual(scheduler.inspectCount, 4)
    }

    func testModificationDateChangeReinspectsThatFile() async throws {
        let urls = try makeFixtures()
        let scheduler = CountingScheduler(status: .end)
        let cache = ScanCache(fileURL: nil)
        let scanner = FolderScanner(scheduler: scheduler, cache: cache)
        _ = try await fileEvents(scanner)
        let url = try XCTUnwrap(urls.first)
        let before = try FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate] as? Date
        let shifted = Date(timeIntervalSince1970: 1_100_000_000)
        try FileManager.default.setAttributes([.modificationDate: shifted], ofItemAtPath: url.path)
        let after = try FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate] as? Date
        XCTAssertNotEqual(before?.timeIntervalSince1970, after?.timeIntervalSince1970)
        _ = try await fileEvents(scanner)
        XCTAssertEqual(scheduler.inspectCount, 4)
    }

    func testUnreadableIsReinspected() async throws {
        try makeFixtures()
        let scheduler = CountingScheduler(status: .unreadable(.ioError))
        let cache = ScanCache(fileURL: nil)
        let scanner = FolderScanner(scheduler: scheduler, cache: cache)
        let first = try await fileEvents(scanner)
        XCTAssertEqual(scheduler.inspectCount, 3)
        XCTAssertEqual(cache.count, 0)
        XCTAssertTrue(first.allSatisfy { isUnreadableIO($0.status) })
        let second = try await fileEvents(scanner)
        XCTAssertEqual(scheduler.inspectCount, 6)
        XCTAssertEqual(second.count, 3)
        XCTAssertEqual(cache.hits, 0)
    }

    func testNilCacheInspectsEveryScan() async throws {
        try makeFixtures()
        let scheduler = CountingScheduler(status: .missing)
        let scanner = FolderScanner(scheduler: scheduler, cache: nil)
        let first = try await fileEvents(scanner)
        XCTAssertEqual(first.map(\.name).sorted(), ["One.mkv", "Three.mkv", "Two.mkv"])
        XCTAssertTrue(first.allSatisfy { isMissing($0.status) })
        XCTAssertEqual(scheduler.inspectCount, 3)
        _ = try await fileEvents(scanner)
        XCTAssertEqual(scheduler.inspectCount, 6)
    }

    @discardableResult
    private func makeFixtures() throws -> [URL] {
        var urls: [URL] = []
        for (name, count) in [("One.mkv", 1), ("Two.mkv", 2), ("Three.mkv", 3)] {
            let url = root.appendingPathComponent(name)
            try Data(repeating: 0xAB, count: count).write(to: url)
            urls.append(url)
        }
        let originals = root.appendingPathComponent("Originals", isDirectory: true)
        try FileManager.default.createDirectory(at: originals, withIntermediateDirectories: true)
        try Data([0x00]).write(to: originals.appendingPathComponent("old.mkv"))
        try Data([0x00]).write(to: root.appendingPathComponent(".hid.mkv"))
        return urls
    }

    private func fileEvents(_ scanner: FolderScanner) async throws -> [ScannedFile] {
        var files: [ScannedFile] = []
        for try await event in scanner.scan(folder: root, scanChildFolders: true) {
            if case let .file(file) = event {
                files.append(file)
            }
        }
        return files
    }

    private func isEnd(_ status: CuesStatus) -> Bool {
        if case .end = status { return true }
        return false
    }

    private func isMissing(_ status: CuesStatus) -> Bool {
        if case .missing = status { return true }
        return false
    }

    private func isUnreadableIO(_ status: CuesStatus) -> Bool {
        if case .unreadable(.ioError) = status { return true }
        return false
    }
}

private final class CountingScheduler: CuesReadScheduling, @unchecked Sendable {
    private let lock = NSLock()
    private let status: CuesStatus
    private var count = 0

    init(status: CuesStatus) {
        self.status = status
    }

    var inspectCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return count
    }

    func inspect(_ url: URL) async -> CuesInspection {
        noteInspection()
        return CuesInspection(status: status)
    }

    /// NSLock is unavailable in async contexts under Swift 6; the counter update stays synchronous.
    private func noteInspection() {
        lock.withLock {
            count += 1
        }
    }
}
