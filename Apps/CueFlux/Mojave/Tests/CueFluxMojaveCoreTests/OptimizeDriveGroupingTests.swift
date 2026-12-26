import XCTest
@testable import CueFluxMojaveCore

final class OptimizeDriveGroupingTests: XCTestCase {
    func testVolumeKeySplitsExternalDisksFromTheStartupDisk() {
        XCTAssertEqual(OptimizeDriveGrouping.key(forPath: "/Volumes/Alpha/Movies/a.mkv"), "/Volumes/Alpha")
        XCTAssertEqual(OptimizeDriveGrouping.key(forPath: "/Volumes/Alpha/nested/b.mkv"), "/Volumes/Alpha")
        XCTAssertEqual(OptimizeDriveGrouping.key(forPath: "/Volumes/My Disk/c.mkv"), "/Volumes/My Disk")
        XCTAssertEqual(OptimizeDriveGrouping.key(forPath: "/Users/me/Movies/d.mkv"), "/")
        XCTAssertEqual(OptimizeDriveGrouping.key(forPath: "/tmp/e.mkv"), "/")
    }

    func testSnapshotRunsOncePerDriveIncludingTwoDrives() {
        let urls = [
            URL(fileURLWithPath: "/Volumes/Alpha/a.mkv"),
            URL(fileURLWithPath: "/Volumes/Alpha/nested/b.mkv"),
            URL(fileURLWithPath: "/Volumes/Beta/c.mkv"),
            URL(fileURLWithPath: "/Users/me/d.mkv"),
            URL(fileURLWithPath: "/Users/me/e.mkv"),
        ]
        var calls: [String] = []
        var cache: [String: String] = [:]
        var values: [String] = []
        for url in urls {
            let value = OptimizeDriveGrouping.snapshot(for: url, cache: &cache, drive: { url -> String in
                calls.append(url.path)
                return OptimizeDriveGrouping.key(forPath: url.path)
            })
            values.append(value)
        }
        XCTAssertEqual(calls.count, 3)
        XCTAssertEqual(values, ["/Volumes/Alpha", "/Volumes/Alpha", "/Volumes/Beta", "/", "/"])
    }
}
