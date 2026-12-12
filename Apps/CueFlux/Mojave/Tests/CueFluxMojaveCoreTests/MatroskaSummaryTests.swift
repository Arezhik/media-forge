import XCTest
@testable import CueFluxMojaveCore

final class MatroskaSummaryTests: XCTestCase {
    func testMatchingFixturesAgreeAndFrontClassifies() throws {
        let endBytes = MatroskaFixture.file(cuesAtFront: false)
        let frontBytes = MatroskaFixture.file(cuesAtFront: true)
        let endURL = URL(fileURLWithPath: "/tmp/cueflux-summary-end.mkv")
        let frontURL = URL(fileURLWithPath: "/tmp/cueflux-summary-front.mkv")
        let (endSourceURL, endSource) = MatroskaFixture.memorySource(endBytes, url: endURL)
        let (frontSourceURL, frontSource) = MatroskaFixture.memorySource(frontBytes, url: frontURL)
        let end = try MatroskaSummaryReader.read(url: endSourceURL, source: endSource)
        let front = try MatroskaSummaryReader.read(url: frontSourceURL, source: frontSource)
        XCTAssertNil(MatroskaSummaryReader.difference(end, front))
        XCTAssertEqual(end.tracks.count, 1)
        XCTAssertEqual(end.tracks.first?.type, 1)
        XCTAssertNil(end.durationNanoseconds)

        let inspection = CuesInspector(source: frontSource).inspectQuiet(url: frontSourceURL)
        XCTAssertEqual(inspection.status, .front)
    }

    func testDurationDifferenceIsReported() {
        let left = MatroskaSummary(tracks: [MatroskaTrack(number: 1, type: 1)], sawTracks: true, durationNanoseconds: 1_000)
        let right = MatroskaSummary(tracks: [MatroskaTrack(number: 1, type: 1)], sawTracks: true, durationNanoseconds: 5_000_000)
        XCTAssertEqual(MatroskaSummaryReader.difference(left, right), "duration differs")
        let otherTracks = MatroskaSummary(tracks: [MatroskaTrack(number: 1, type: 2)], sawTracks: true, durationNanoseconds: 1_000)
        XCTAssertEqual(MatroskaSummaryReader.difference(left, otherTracks), "track count differs")
    }
}
