import Foundation
import XCTest
@testable import CueFluxCore

final class ScanCacheTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent("ScanCacheTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let directory {
            try? FileManager.default.removeItem(at: directory)
        }
        directory = nil
    }

    func testHitReturnsStoredStatus() {
        let cache = ScanCache(fileURL: nil)
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        cache.store(path: "/a.mkv", size: 10, modified: date, status: .end)
        XCTAssertEqual(label(cache.lookup(path: "/a.mkv", size: 10, modified: date)), label(.end))
        XCTAssertEqual(cache.hits, 1)
    }

    func testSizeChangeIsAMiss() {
        let cache = ScanCache(fileURL: nil)
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        cache.store(path: "/a.mkv", size: 10, modified: date, status: .end)
        XCTAssertNil(cache.lookup(path: "/a.mkv", size: 11, modified: date))
    }

    func testModifiedChangeIsAMiss() {
        let cache = ScanCache(fileURL: nil)
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        cache.store(path: "/a.mkv", size: 10, modified: date, status: .front)
        XCTAssertNil(cache.lookup(path: "/a.mkv", size: 10, modified: date.addingTimeInterval(0.001)))
    }

    func testNilModifiedNeverCaches() {
        let cache = ScanCache(fileURL: nil)
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        cache.store(path: "/a.mkv", size: 10, modified: nil, status: .end)
        XCTAssertNil(cache.lookup(path: "/a.mkv", size: 10, modified: nil))
        XCTAssertNil(cache.lookup(path: "/a.mkv", size: 10, modified: date))
        XCTAssertEqual(cache.count, 0)
    }

    func testUnreadableIsNotStored() {
        let cache = ScanCache(fileURL: nil)
        cache.store(
            path: "/a.mkv",
            size: 10,
            modified: Date(timeIntervalSince1970: 1_700_000_000),
            status: .unreadable(.ioError)
        )
        XCTAssertEqual(cache.count, 0)
    }

    func testSaveRoundTripsStatuses() throws {
        let url = directory.appendingPathComponent("roundtrip.json")
        let cache = ScanCache(fileURL: url)
        let date = Date(timeIntervalSince1970: 1_700_000_100)
        let samples: [(String, Int64, CuesStatus)] = [
            ("/front.mkv", 1, .front),
            ("/end.mkv", 2, .end),
            ("/missing.mkv", 3, .missing),
            ("/dont.mkv", 4, .corrupt(.dontParse)),
            ("/cluster.mkv", 5, .corrupt(.cueDoesNotPointToCluster)),
            ("/order.mkv", 6, .corrupt(.cueTimesNotInOrder)),
            ("/novideo.mkv", 7, .corrupt(.noVideoTrackCues)),
        ]
        for sample in samples {
            cache.store(path: sample.0, size: sample.1, modified: date, status: sample.2)
        }
        cache.save()
        let reloaded = ScanCache(fileURL: url)
        for sample in samples {
            let found = reloaded.lookup(path: sample.0, size: sample.1, modified: date)
            XCTAssertEqual(label(found), label(sample.2), sample.0)
        }
    }

    func testCorruptFilesLoadAsEmpty() throws {
        let missing = ScanCache(fileURL: directory.appendingPathComponent("missing.json"))
        XCTAssertEqual(missing.count, 0)
        XCTAssertNil(missing.lookup(path: "/a.mkv", size: 1, modified: Date(timeIntervalSince1970: 1)))

        let garbageURL = directory.appendingPathComponent("garbage.json")
        try Data("garbage".utf8).write(to: garbageURL)
        let garbage = ScanCache(fileURL: garbageURL)
        XCTAssertEqual(garbage.count, 0)

        let versionURL = directory.appendingPathComponent("version.json")
        try Data("{\"version\":2,\"tick\":0,\"entries\":[]}".utf8).write(to: versionURL)
        let versioned = ScanCache(fileURL: versionURL)
        XCTAssertEqual(versioned.count, 0)
    }

    func testLRUDropsLeastRecent() throws {
        let url = directory.appendingPathComponent("lru.json")
        let cache = ScanCache(fileURL: url, maxEntries: 3, maxBytes: 10_000_000)
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        cache.store(path: "a", size: 1, modified: date, status: .front)
        cache.store(path: "b", size: 1, modified: date, status: .end)
        cache.store(path: "c", size: 1, modified: date, status: .missing)
        XCTAssertEqual(label(cache.lookup(path: "a", size: 1, modified: date)), label(.front))
        cache.store(path: "d", size: 1, modified: date, status: .corrupt(.dontParse))
        cache.save()
        let reloaded = ScanCache(fileURL: url, maxEntries: 3, maxBytes: 10_000_000)
        XCTAssertNil(reloaded.lookup(path: "b", size: 1, modified: date))
        XCTAssertEqual(label(reloaded.lookup(path: "a", size: 1, modified: date)), label(.front))
        XCTAssertEqual(label(reloaded.lookup(path: "c", size: 1, modified: date)), label(.missing))
        XCTAssertEqual(label(reloaded.lookup(path: "d", size: 1, modified: date)), label(.corrupt(.dontParse)))
    }

    func testByteLimitDropsOldest() throws {
        let url = directory.appendingPathComponent("bytes.json")
        let cache = ScanCache(fileURL: url, maxEntries: 1000, maxBytes: 600)
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        let padding = String(repeating: "A", count: 80)
        var oldest = ""
        var newest = ""
        for index in 0..<20 {
            let path = String(format: "p%02d-%@", index, padding)
            if index == 0 { oldest = path }
            if index == 19 { newest = path }
            cache.store(path: path, size: Int64(index + 1), modified: date, status: .end)
        }
        cache.save()
        let size = try Data(contentsOf: url).count
        XCTAssertLessThanOrEqual(size, 600)
        let reloaded = ScanCache(fileURL: url, maxEntries: 1000, maxBytes: 600)
        XCTAssertNotNil(reloaded.lookup(path: newest, size: 20, modified: date))
        XCTAssertNil(reloaded.lookup(path: oldest, size: 1, modified: date))
    }

    func testLaterStoreReplacesMismatchedEntry() {
        let cache = ScanCache(fileURL: nil)
        let d1 = Date(timeIntervalSince1970: 1_000)
        let d2 = Date(timeIntervalSince1970: 2_000)
        cache.store(path: "/a.mkv", size: 10, modified: d1, status: .front)
        XCTAssertNil(cache.lookup(path: "/a.mkv", size: 11, modified: d2))
        cache.store(path: "/a.mkv", size: 11, modified: d2, status: .end)
        XCTAssertEqual(label(cache.lookup(path: "/a.mkv", size: 11, modified: d2)), label(.end))
    }

    func testResetCountersZeroesHitsAndMisses() {
        let cache = ScanCache(fileURL: nil)
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        cache.store(path: "/a.mkv", size: 10, modified: date, status: .end)
        _ = cache.lookup(path: "/a.mkv", size: 10, modified: date)
        _ = cache.lookup(path: "/missing.mkv", size: 10, modified: date)
        cache.resetCounters()
        XCTAssertEqual(cache.hits, 0)
        XCTAssertEqual(cache.misses, 0)
    }

    private func label(_ status: CuesStatus?) -> String {
        guard let status else { return "nil" }
        switch status {
        case .front:
            return "front"
        case .end:
            return "end"
        case .missing:
            return "missing"
        case .corrupt(let reason):
            switch reason {
            case .dontParse:
                return "corrupt.dontParse"
            case .cueDoesNotPointToCluster:
                return "corrupt.cueDoesNotPointToCluster"
            case .cueTimesNotInOrder:
                return "corrupt.cueTimesNotInOrder"
            case .noVideoTrackCues:
                return "corrupt.noVideoTrackCues"
            }
        case .unreadable(let reason):
            switch reason {
            case .notEBML:
                return "unreadable.notEBML"
            case .truncatedHeader:
                return "unreadable.truncatedHeader"
            case .ioError:
                return "unreadable.ioError"
            case .permissionDenied:
                return "unreadable.permissionDenied"
            }
        }
    }
}
