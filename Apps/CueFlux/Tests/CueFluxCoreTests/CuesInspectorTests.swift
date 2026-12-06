import XCTest
import MediaCore
@testable import CueFluxCore

final class CuesInspectorTests: XCTestCase {
    private let logger = CaptureCuesLogger()

    override func tearDown() {
        logger.lines.removeAll()
        super.tearDown()
    }

    func testFrontAndEnd() {
        let front = inspect(MatroskaFixture.file(cuesAtFront: true))
        XCTAssertEqual(front.status, .front)
        XCTAssertLessThan(front.cuesOffset ?? 0, front.firstClusterOffset ?? 0)

        let end = inspect(MatroskaFixture.file(cuesAtFront: false))
        XCTAssertEqual(end.status, .end)
        XCTAssertGreaterThan(end.cuesOffset ?? 0, end.firstClusterOffset ?? -1)
    }

    func testWebMDocTypeIsReadable() {
        let inspection = inspect(MatroskaFixture.file(docType: "webm", cuesAtFront: true))
        XCTAssertEqual(inspection.status, .front)
    }

    func testMissingCues() {
        let inspection = inspect(MatroskaFixture.file(includeCues: false))
        XCTAssertEqual(inspection.status, .missing)
    }

    func testCorruptDontParse() {
        let inspection = inspect(MatroskaFixture.file(cuesPayloadOverride: Data([0xFF])))
        XCTAssertEqual(inspection.status, .corrupt(.dontParse))
        XCTAssertEqual(inspection.status.reasonText, "don't parse")
    }

    func testCorruptCueDoesNotPointAtCluster() {
        let inspection = inspect(MatroskaFixture.file(cues: [
            MatroskaFixture.CueSpec(time: 0, track: 1, clusterPosition: 0)
        ]))
        XCTAssertEqual(inspection.status, .corrupt(.cueDoesNotPointToCluster))
    }

    func testCorruptTimesOutOfOrder() {
        let inspection = inspect(MatroskaFixture.file(cues: [
            MatroskaFixture.CueSpec(time: 0, track: 1, clusterPosition: nil),
            MatroskaFixture.CueSpec(time: 50, track: 1, clusterPosition: nil),
            MatroskaFixture.CueSpec(time: 10, track: 1, clusterPosition: nil)
        ]))
        XCTAssertEqual(inspection.status, .corrupt(.cueTimesNotInOrder))
    }

    func testCorruptNoVideoTrackCues() {
        let inspection = inspect(MatroskaFixture.file(
            tracks: [(number: 1, type: 1), (number: 2, type: 0x11)],
            cues: [MatroskaFixture.CueSpec(time: 0, track: 2, clusterPosition: nil)]
        ))
        XCTAssertEqual(inspection.status, .corrupt(.noVideoTrackCues))
    }

    func testSkipsVideoCheckWhenTracksAreOutsideTheHeaderWindow() {
        let inspection = inspect(MatroskaFixture.file(
            cuesAtFront: false,
            tracks: [(number: 7, type: 2)],
            cues: [MatroskaFixture.CueSpec(time: 0, track: 99, clusterPosition: nil)],
            pushTracksPastHeader: true
        ))
        XCTAssertEqual(inspection.status, .end)
    }

    func testPeekChecksTheFirst64CuePointsAndTheLast() {
        var cues: [MatroskaFixture.CueSpec] = []
        for time in 0..<66 {
            let bad = time == 64
            cues.append(MatroskaFixture.CueSpec(
                time: UInt64(time),
                track: 1,
                clusterPosition: bad ? 0 : nil
            ))
        }
        let skipped = inspect(MatroskaFixture.file(cues: cues))
        XCTAssertEqual(skipped.status, .end)

        cues[65] = MatroskaFixture.CueSpec(time: 65, track: 1, clusterPosition: 0)
        let lastBad = inspect(MatroskaFixture.file(cues: cues))
        XCTAssertEqual(lastBad.status, .corrupt(.cueDoesNotPointToCluster))
    }

    func testUnreadableNotEBMLTruncatedAndEmpty() {
        XCTAssertEqual(inspect(Data("hello".utf8)).status, .unreadable(.notEBML))
        XCTAssertEqual(inspect(Data([0x1A, 0x45, 0xDF])).status, .unreadable(.truncatedHeader))
        XCTAssertEqual(inspect(Data()).status, .unreadable(.truncatedHeader))
    }

    func testUnreadablePermissionAndIO() {
        let url = URL(fileURLWithPath: "/tmp/cueflux-denied.mkv")
        let denied = CuesByteSource(
            size: { _ in throw NSError(domain: NSPOSIXErrorDomain, code: Int(EACCES)) },
            read: { _, _, _ in Data() }
        )
        let inspector = CuesInspector(source: denied, log: logger)
        XCTAssertEqual(inspector.inspect(url: url).status, .unreadable(.permissionDenied))

        let io = CuesByteSource(
            size: { _ in throw NSError(domain: NSPOSIXErrorDomain, code: Int(EIO)) },
            read: { _, _, _ in Data() }
        )
        XCTAssertEqual(CuesInspector(source: io, log: logger).inspect(url: url).status, .unreadable(.ioError))
    }

    func testLogsOneLinePerFile() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("cueflux-log-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let log = DebugLog(homeDirectory: "/tmp", timeZone: TimeZone(secondsFromGMT: 0)!)
        log.configure(appName: "CueFlux", directory: directory, homeDirectory: "/tmp", timeZone: TimeZone(secondsFromGMT: 0)!)
        // The inspector uses the shared log. Point the shared instance at the same folder.
        DebugLog.shared.configure(appName: "CueFlux", directory: directory, homeDirectory: "/tmp", timeZone: TimeZone(secondsFromGMT: 0)!)
        defer { DebugLog.shared.reset() }
        _ = log

        let data = MatroskaFixture.file(cuesAtFront: true)
        let (url, source) = MatroskaFixture.memorySource(data, url: URL(fileURLWithPath: "/Movies/Clip.mkv"))
        let inspection = CuesInspector(source: source, log: DebugCuesLogger()).inspect(url: url)
        XCTAssertEqual(inspection.status, .front)
        let text = DebugLog.shared.recentText()
        XCTAssertTrue(text.contains("Cues Front Clip.mkv"), text)
        XCTAssertEqual(text.split(separator: "\n").count, 1)
    }

    private func inspect(_ data: Data) -> CuesInspection {
        let (url, source) = MatroskaFixture.memorySource(data)
        return CuesInspector(source: source, log: logger).inspect(url: url)
    }
}

final class CaptureCuesLogger: CuesLogging, @unchecked Sendable {
    var lines: [String] = []

    func recordedInspection(name: String, status: CuesStatus) {
        lines.append("\(status.word) \(name)")
    }
}
