@testable import CueFluxMojaveCore
import XCTest
import Foundation

final class FlaggedCSVTests: XCTestCase {
    func testTextMatchesTheFlaggedRowsInOrder() {
        XCTAssertEqual(FlaggedCSV.text(for: sampleFiles()), expectedText(rows: expectedRows()))
    }

    func testReversedInputReversesRows() {
        let reversed = Array(sampleFiles().reversed())
        XCTAssertEqual(FlaggedCSV.text(for: reversed), expectedText(rows: Array(expectedRows().reversed())))
    }

    func testEmptyAndUnflaggedListsAreHeaderOnly() {
        let header = "Name,Folder,Size,Cues,Detail\r\n"
        XCTAssertEqual(FlaggedCSV.text(for: []), header)
        let frontOnly = [
            scanned(name: "Front.mkv", folder: "", size: 3, status: .front),
            scanned(name: "Also.mkv", folder: "Keep", size: 8, status: .front),
        ]
        XCTAssertEqual(FlaggedCSV.text(for: frontOnly), header)
    }

    func testDataStartsWithUTF8BOMAndDecodesToText() throws {
        let files = sampleFiles()
        let data = FlaggedCSV.data(for: files)
        XCTAssertEqual(Array(data.prefix(3)), [0xEF, 0xBB, 0xBF])
        let body = Data(data.dropFirst(3))
        let decoded = try XCTUnwrap(String(data: body, encoding: .utf8))
        XCTAssertEqual(decoded, FlaggedCSV.text(for: files))
    }

    func testFieldQuotesOnlyWhenRequired() {
        XCTAssertEqual(FlaggedCSV.field("plain"), "plain")
        XCTAssertEqual(FlaggedCSV.field("has\rcr"), "\"has\rcr\"")
        XCTAssertEqual(FlaggedCSV.field("say \"hi\""), "\"say \"\"hi\"\"\"")
    }

    func testDefaultFileName() {
        let date = utcDate(year: 2026, month: 12, day: 5, hour: 12)
        let zone = TimeZone(secondsFromGMT: 0)!
        XCTAssertEqual(
            FlaggedCSV.defaultFileName(folderName: "MOVIES", date: date, timeZone: zone),
            "CueFlux flagged – MOVIES – 2026-12-05.csv"
        )
        XCTAssertEqual(
            FlaggedCSV.defaultFileName(folderName: "A/B:C", date: date, timeZone: zone),
            "CueFlux flagged – A-B-C – 2026-12-05.csv"
        )
        XCTAssertEqual(
            FlaggedCSV.defaultFileName(folderName: "", date: date, timeZone: zone),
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
        (["Name,Folder,Size,Cues,Detail"] + rows).map { $0 + "\r\n" }.joined()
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

    private func utcDate(year: Int, month: Int, day: Int, hour: Int) -> Date {
        var parts = DateComponents()
        parts.calendar = Calendar(identifier: .gregorian)
        parts.timeZone = TimeZone(secondsFromGMT: 0)
        parts.year = year
        parts.month = month
        parts.day = day
        parts.hour = hour
        parts.minute = 0
        parts.second = 0
        return parts.date!
    }
}
