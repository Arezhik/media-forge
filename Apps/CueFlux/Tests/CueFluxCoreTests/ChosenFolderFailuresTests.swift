import XCTest
@testable import CueFluxCore

final class ChosenFolderFailuresTests: XCTestCase {
    func testAnotherFolderUnavailableNamesTheFolderAndUsesTheReplaceTag() {
        let failure = OptimizeFailure.anotherFolderUnavailable(displayName: "Parked")
        XCTAssertEqual(failure.tag, OptimizeFailureTag.replace)
        XCTAssertEqual(
            failure.detail,
            "“Parked” isn’t available. The original wasn’t changed and the copy was deleted. Reconnect and try again. Later files fail the same way."
        )
    }

    func testAnotherFolderMoveFailedCarriesTheReason() {
        let failure = OptimizeFailure.anotherFolderMoveFailed(displayName: "Parked", reason: "disk locked")
        XCTAssertEqual(failure.tag, OptimizeFailureTag.replace)
        XCTAssertEqual(
            failure.detail,
            "The original couldn’t be moved to “Parked”: disk locked. Nothing was replaced and the copy was deleted."
        )
    }
}
