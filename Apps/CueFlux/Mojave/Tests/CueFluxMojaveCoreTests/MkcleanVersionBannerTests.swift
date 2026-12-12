import XCTest
@testable import CueFluxMojaveCore

final class MkcleanVersionBannerTests: XCTestCase {
    func testAcceptsVersionBannerWhenUpstreamExitsMinusOne() {
        XCTAssertTrue(
            MkcleanVersionBanner.accepts(exitStatus: -1, output: "mkclean v0.9.0\n")
        )
    }

    func testRejectsWrongStatusAndMissingMarker() {
        XCTAssertFalse(
            MkcleanVersionBanner.accepts(exitStatus: 1, output: "mkclean v0.9.0\n")
        )
        XCTAssertFalse(
            MkcleanVersionBanner.accepts(exitStatus: -1, output: "error\n")
        )
    }
}
