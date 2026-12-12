import Foundation
import XCTest
@testable import CueFluxCore

final class FlaggedCSVTests: XCTestCase {
    func testTextMatchesFlaggedRowsInOrder() {
        XCTAssertEqual(FlaggedCSV.text(for: sampleFiles()), expectedText(rows: expectedRows()))
    }

    func testReversedInputReversesRows() {
        let rows = Array(expectedRows().reversed())
        XCTAssertEqual(FlaggedCSV.text(for: Array(sampleFiles().reversed())), expectedText(rows: rows))
    }

    func testEmptyAndAllFrontListsAreHeaderOnly() {
        let header = FlaggedCSV.header + "\r\n"
        XCTAssertEqual(FlaggedCSV.text(for: []), header)
        let front = scanned(name: "Front.mkv", folder: "", size: 3, status: .front)
        XCTAssertEqual(FlaggedCSV.text(for: [front]), header)
    }

    func testDataStartsWithUTF8BOM() {
        let files = sampleFiles()
        let data = FlaggedCSV.data(for: files)
        XCTAssertEqual([UInt8](data.prefix(3)), [0xEF, 0xBB, 0xBF])
        let body = Data(data.dropFirst(3))
        XCTAssertEqual(String(data: body, encoding: .utf8), FlaggedCSV.text(for: files))
    }

    func testFieldQuotesOnlyWhenNeeded() {
        XCTAssertEqual(FlaggedCSV.field("plain"), "plain")
        XCTAssertEqual(FlaggedCSV.field("a\rb"), "\"a\rb\"")
        XCTAssertEqual(FlaggedCSV.field("say \"hi\""), "\"say \"\"hi\"\"\"")
    }

    func testDefaultFileName() throws {
        let date = try utcDate()
        let utc = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        XCTAssertEqual(
            FlaggedCSV.defaultFileName(folderName: "MOVIES", date: date, timeZone: utc),
            "CueFlux flagged – MOVIES – 2026-12-05.csv"
        )
        XCTAssertEqual(
            FlaggedCSV.defaultFileName(folderName: "A/B:C", date: date, timeZone: utc),
            "CueFlux flagged – A-B-C – 2026-12-05.csv"
        )
        XCTAssertEqual(
            FlaggedCSV.defaultFileName(folderName: "", date: date, timeZone: utc),
            "CueFlux flagged – Folder – 2026-12-05.csv"
        )
    }

    private func sampleFiles() -> [ScannedFile] {
        [
            scanned(name: "A.mkv", folder: "", size: 1234, status: .end),
            scanned(name: "B, \"x\".mkv", folder: "Season 1", size: 5, status: .missing),
            scanned(name: "C.mkv", folder: "a,b", size: 0, status: .corrupt(.dontParse)),
            scanned(name: "line\nbreak.mkv", folder: "", size: 7, status: .unreadable(.permissionDenied)),
            scanned(name: "Front.mkv", folder: "", size: 3, status: .front),
            scanned(name: "Café – 日本.mkv", folder: "Ä", size: 99, status: .corrupt(.cueTimesNotInOrder)),
        ]
    }

    private func expectedRows() -> [String] {
        [
            "A.mkv,,1234,End,",
            "\"B, \"\"x\"\".mkv\",Season 1,5,Missing,",
            "C.mkv,\"a,b\",0,Corrupt,don't parse",
            "\"line\nbreak.mkv\",,7,Unreadable,permission denied",
            "Café – 日本.mkv,Ä,99,Corrupt,cue times aren't in order",
        ]
    }

    private func expectedText(rows: [String]) -> String {
        ([FlaggedCSV.header] + rows).map { $0 + "\r\n" }.joined()
    }

    private func scanned(name: String, folder: String, size: Int64, status: CuesStatus) -> ScannedFile {
        ScannedFile(
            url: URL(fileURLWithPath: "/tmp/\(name)"),
            name: name,
            relativeFolder: folder,
            size: size,
            status: status
        )
    }

    private func utcDate() throws -> Date {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        formatter.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        return try XCTUnwrap(formatter.date(from: "2026-12-05T12:00:00Z"))
    }
}
