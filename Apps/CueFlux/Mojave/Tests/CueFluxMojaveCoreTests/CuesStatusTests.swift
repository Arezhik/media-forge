import XCTest
@testable import CueFluxMojaveCore

final class CuesStatusTests: XCTestCase {
    func testCENCOMOffsets() {
        // Real CENCOM files, recorded as offsets. Before mkclean the Cues sit at the end.
        let before = CuesPlacement.status(cuesOffset: 819_262_737, firstClusterOffset: 8_518)
        XCTAssertEqual(before, .end)
        XCTAssertTrue(before.isFlagged)
        XCTAssertTrue(before.isOptimizable)
        XCTAssertTrue(before.startsChecked)

        // After mkclean the Cues sit in front of the first Cluster.
        let after = CuesPlacement.status(cuesOffset: 3_308, firstClusterOffset: 8_518)
        XCTAssertEqual(after, .front)
        XCTAssertFalse(after.isFlagged)
        XCTAssertFalse(after.isOptimizable)
        XCTAssertFalse(after.startsChecked)
    }

    func testFlaggedAndOptimizable() {
        XCTAssertFalse(CuesStatus.front.isFlagged)
        for status in [CuesStatus.end, .missing, .corrupt(.dontParse), .unreadable(.notEBML)] {
            XCTAssertTrue(status.isFlagged, "\(status)")
        }
        XCTAssertTrue(CuesStatus.end.isOptimizable)
        XCTAssertTrue(CuesStatus.missing.isOptimizable)
        XCTAssertTrue(CuesStatus.corrupt(.cueTimesNotInOrder).isOptimizable)
        XCTAssertFalse(CuesStatus.unreadable(.permissionDenied).isOptimizable)
        XCTAssertFalse(CuesStatus.front.startsChecked)
        XCTAssertFalse(CuesStatus.unreadable(.ioError).startsChecked)
        XCTAssertTrue(CuesStatus.missing.startsChecked)
    }

    func testReasonTextIsExact() {
        XCTAssertEqual(CuesCorruptReason.dontParse.text, "don't parse")
        XCTAssertEqual(CuesCorruptReason.cueDoesNotPointToCluster.text, "a cue doesn't point to a Cluster")
        XCTAssertEqual(CuesCorruptReason.cueTimesNotInOrder.text, "cue times aren't in order")
        XCTAssertEqual(CuesCorruptReason.noVideoTrackCues.text, "there are no video-track cues")
        XCTAssertEqual(CuesCorruptReason.dontParse.tooltipFragment, "they don't parse")
        XCTAssertEqual(CuesUnreadableReason.notEBML.text, "not EBML")
        XCTAssertEqual(CuesUnreadableReason.truncatedHeader.text, "truncated header")
        XCTAssertEqual(CuesUnreadableReason.ioError.text, "I/O error")
        XCTAssertEqual(CuesUnreadableReason.permissionDenied.text, "permission denied")
    }

    func testSeverityOrder() {
        let ranks = [
            CuesStatus.unreadable(.notEBML),
            .corrupt(.dontParse),
            .missing,
            .end,
            .front
        ].map(\.severityRank)
        XCTAssertEqual(ranks, [0, 1, 2, 3, 4])
    }
}
