import XCTest
@testable import PGSCore

final class SkippedDropBannerTests: XCTestCase {
    func testSkippedOnlyKeepsTheSecondLineAndWarningLabel() {
        let banner = SkippedDropBanner.recorded(skippedFileCount: 4, queuedCount: 0)
        XCTAssertEqual(banner?.title, "4 files skipped: not .sup or .mkv")
        XCTAssertEqual(banner?.detail, SkippedDropBanner.skippedOnlyDetail)
        XCTAssertEqual(
            banner?.accessibilityLabel,
            "Warning. 4 files skipped: not .sup or .mkv. Nothing was queued to convert. PGS2SRT reads .sup and .mkv files."
        )
        XCTAssertEqual(banner?.isSkippedOnly, true)
    }

    func testSingularTitle() {
        let banner = SkippedDropBanner.recorded(skippedFileCount: 1, queuedCount: 0)
        XCTAssertEqual(banner?.title, "1 file skipped: not .sup or .mkv")
        XCTAssertEqual(
            banner?.accessibilityLabel,
            "Warning. 1 file skipped: not .sup or .mkv. Nothing was queued to convert. PGS2SRT reads .sup and .mkv files."
        )
    }

    func testMixedDropOmitsTheNothingQueuedLine() {
        let banner = SkippedDropBanner.recorded(skippedFileCount: 2, queuedCount: 1)
        XCTAssertEqual(banner?.title, "2 files skipped: not .sup or .mkv")
        XCTAssertNil(banner?.detail)
        XCTAssertEqual(banner?.isSkippedOnly, false)
        XCTAssertEqual(banner?.accessibilityLabel, "Warning. 2 files skipped: not .sup or .mkv.")
    }

    func testSupportedOnlyDropReturnsNil() {
        XCTAssertNil(SkippedDropBanner.recorded(skippedFileCount: 0, queuedCount: 3))
    }
}
