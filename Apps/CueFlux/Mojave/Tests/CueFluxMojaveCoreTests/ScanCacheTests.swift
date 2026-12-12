@testable import CueFluxMojaveCore
import XCTest
import Foundation

final class ScanCacheTests: XCTestCase {
    private var directory: URL?

    override func setUp() {
        super.setUp()
        let folder = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent("ScanCacheTests-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        directory = folder
    }

    override func tearDown() {
        if let directory {
            try? FileManager.default.removeItem(at: directory)
        }
        directory = nil
        super.tearDown()
    }

    func testHitReturnsStoredStatus() {
        let cache = ScanCache(fileURL: nil)
        let when = Date(timeIntervalSince1970: 1_700_000_000)
        cache.store(path: "/a.mkv", size: 10, modified: when, status: .front)
        XCTAssertEqual(cache.lookup(path: "/a.mkv", size: 10, modified: when), .front)
        XCTAssertEqual(cache.hits, 1)
    }

    func testSizeChangeIsAMiss() {
        let cache = ScanCache(fileURL: nil)
        let when = Date(timeIntervalSince1970: 1_700_000_000)
        cache.store(path: "/a.mkv", size: 10, modified: when, status: .end)
        XCTAssertNil(cache.lookup(path: "/a.mkv", size: 11, modified: when))
        XCTAssertEqual(cache.misses, 1)
        XCTAssertEqual(cache.hits, 0)
    }

    func testModifiedChangeByAMillisecondIsAMiss() {
        let cache = ScanCache(fileURL: nil)
        let when = Date(timeIntervalSince1970: 1_700_000_000)
        cache.store(path: "/a.mkv", size: 10, modified: when, status: .missing)
        let shifted = when.addingTimeInterval(0.001)
        XCTAssertNil(cache.lookup(path: "/a.mkv", size: 10, modified: shifted))
        XCTAssertEqual(cache.misses, 1)
    }

    func testNilModifiedNeverCaches() {
        let cache = ScanCache(fileURL: nil)
        let when = Date(timeIntervalSince1970: 1_700_000_000)
        cache.store(path: "/a.mkv", size: 10, modified: nil, status: .front)
        XCTAssertNil(cache.lookup(path: "/a.mkv", size: 10, modified: nil))
        XCTAssertNil(cache.lookup(path: "/a.mkv", size: 10, modified: when))
        XCTAssertEqual(cache.count, 0)
        XCTAssertEqual(cache.hits, 0)
        XCTAssertEqual(cache.misses, 2)
    }

    func testUnreadableIsNotStored() {
        let cache = ScanCache(fileURL: nil)
        let when = Date(timeIntervalSince1970: 1_700_000_000)
        cache.store(path: "/a.mkv", size: 10, modified: when, status: .unreadable(.ioError))
        XCTAssertEqual(cache.count, 0)
        XCTAssertNil(cache.lookup(path: "/a.mkv", size: 10, modified: when))
    }

    func testSaveRoundTripsStoredStatuses() throws {
        let url = try cacheFile("roundtrip.json")
        let when = Date(timeIntervalSince1970: 1_700_000_000)
        let cache = ScanCache(fileURL: url)
        let samples: [(String, Int64, CuesStatus)] = [
            ("/front.mkv", 1, .front),
            ("/end.mkv", 2, .end),
            ("/missing.mkv", 3, .missing),
            ("/dont.mkv", 4, .corrupt(.dontParse)),
            ("/cluster.mkv", 5, .corrupt(.cueDoesNotPointToCluster)),
            ("/order.mkv", 6, .corrupt(.cueTimesNotInOrder)),
            ("/video.mkv", 7, .corrupt(.noVideoTrackCues)),
        ]
        for sample in samples {
            cache.store(path: sample.0, size: sample.1, modified: when, status: sample.2)
        }
        cache.save()
        let reloaded = ScanCache(fileURL: url)
        for sample in samples {
            XCTAssertEqual(reloaded.lookup(path: sample.0, size: sample.1, modified: when), sample.2)
        }
    }

    func testMissingGarbageAndOtherVersionsLoadEmpty() throws {
        let missing = ScanCache(fileURL: try cacheFile("absent.json"))
        XCTAssertNil(missing.lookup(path: "/a.mkv", size: 1, modified: Date(timeIntervalSince1970: 1)))
        XCTAssertEqual(missing.count, 0)

        let garbageURL = try cacheFile("garbage.json")
        try Data("garbage".utf8).write(to: garbageURL)
        let garbage = ScanCache(fileURL: garbageURL)
        XCTAssertNil(garbage.lookup(path: "/a.mkv", size: 1, modified: Date(timeIntervalSince1970: 1)))
        XCTAssertEqual(garbage.count, 0)

        let versionURL = try cacheFile("version.json")
        try Data("{\"version\":2,\"tick\":0,\"entries\":[]}".utf8).write(to: versionURL)
        let other = ScanCache(fileURL: versionURL)
        XCTAssertNil(other.lookup(path: "/a.mkv", size: 1, modified: Date(timeIntervalSince1970: 1)))
        XCTAssertEqual(other.count, 0)
    }

    func testLeastRecentlyUsedEntryIsDropped() throws {
        let url = try cacheFile("lru.json")
        let when = Date(timeIntervalSince1970: 100)
        let cache = ScanCache(fileURL: url, maxEntries: 3, maxBytes: 10_000_000)
        cache.store(path: "a", size: 1, modified: when, status: .front)
        cache.store(path: "b", size: 1, modified: when, status: .end)
        cache.store(path: "c", size: 1, modified: when, status: .missing)
        XCTAssertEqual(cache.lookup(path: "a", size: 1, modified: when), .front)
        cache.store(path: "d", size: 1, modified: when, status: .corrupt(.dontParse))
        cache.save()

        let reloaded = ScanCache(fileURL: url)
        XCTAssertNil(reloaded.lookup(path: "b", size: 1, modified: when))
        XCTAssertEqual(reloaded.lookup(path: "a", size: 1, modified: when), .front)
        XCTAssertEqual(reloaded.lookup(path: "c", size: 1, modified: when), .missing)
        XCTAssertEqual(reloaded.lookup(path: "d", size: 1, modified: when), .corrupt(.dontParse))
    }

    func testByteLimitKeepsNewestAndDropsOldest() throws {
        let url = try cacheFile("bytes.json")
        let when = Date(timeIntervalSince1970: 50)
        let cache = ScanCache(fileURL: url, maxEntries: 1000, maxBytes: 600)
        var paths: [String] = []
        for index in 0..<20 {
            let path = String(repeating: "p", count: 40) + "-\(index)-" + String(repeating: "q", count: 20)
            paths.append(path)
            cache.store(path: path, size: Int64(index + 1), modified: when, status: .end)
        }
        cache.save()
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        let bytes = (attributes[.size] as? NSNumber)?.intValue ?? Int.max
        XCTAssertLessThanOrEqual(bytes, 600)

        let reloaded = ScanCache(fileURL: url)
        XCTAssertEqual(reloaded.lookup(path: paths[19], size: 20, modified: when), .end)
        XCTAssertNil(reloaded.lookup(path: paths[0], size: 1, modified: when))
    }

    func testMismatchThenStoreReplacesTheEntry() {
        let cache = ScanCache(fileURL: nil)
        let first = Date(timeIntervalSince1970: 1_000)
        let second = Date(timeIntervalSince1970: 2_000)
        cache.store(path: "/a.mkv", size: 10, modified: first, status: .front)
        XCTAssertNil(cache.lookup(path: "/a.mkv", size: 11, modified: second))
        cache.store(path: "/a.mkv", size: 11, modified: second, status: .end)
        XCTAssertEqual(cache.lookup(path: "/a.mkv", size: 11, modified: second), .end)
        XCTAssertEqual(cache.hits, 1)
        XCTAssertEqual(cache.misses, 1)
    }

    func testResetCountersZeroesHitsAndMisses() {
        let cache = ScanCache(fileURL: nil)
        let when = Date(timeIntervalSince1970: 1)
        cache.store(path: "/a.mkv", size: 1, modified: when, status: .front)
        XCTAssertEqual(cache.lookup(path: "/a.mkv", size: 1, modified: when), .front)
        XCTAssertNil(cache.lookup(path: "/missing.mkv", size: 1, modified: when))
        XCTAssertEqual(cache.hits, 1)
        XCTAssertEqual(cache.misses, 1)
        cache.resetCounters()
        XCTAssertEqual(cache.hits, 0)
        XCTAssertEqual(cache.misses, 0)
        XCTAssertEqual(cache.count, 1)
    }

    private func cacheFile(_ name: String) throws -> URL {
        let folder = try XCTUnwrap(directory)
        return folder.appendingPathComponent(name)
    }
}
