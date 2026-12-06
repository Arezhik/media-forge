import XCTest
@testable import CueFluxCore

final class ScannedFileTests: XCTestCase {
    func testSelectionStartsCheckedForOptimizableRows() {
        let files = sample()
        var selection = ScanSelection(files: files)
        XCTAssertFalse(selection.isChecked(files[0]))
        XCTAssertTrue(selection.isChecked(files[1]))
        XCTAssertTrue(selection.isChecked(files[2]))
        XCTAssertTrue(selection.isChecked(files[3]))
        XCTAssertFalse(selection.isChecked(files[4]))

        selection.deselectAll()
        XCTAssertEqual(selection.checkedCount, 0)
        selection.selectAllOptimizable(files)
        XCTAssertEqual(selection.checkedCount, 3)
        XCTAssertFalse(selection.isChecked(files[0]))
        XCTAssertFalse(selection.isChecked(files[4]))
    }

    func testFilterKeepsFlaggedCount() {
        let files = sample()
        XCTAssertEqual(ScanList.flaggedCount(files), 4)
        XCTAssertEqual(ScanList.filtered(files, filter: .allFiles).count, 5)
        let needs = ScanList.filtered(files, filter: .needsOptimization)
        XCTAssertEqual(needs.map(\.name), ["b.mkv", "c.mkv", "d.mkv", "e.mkv"])
        XCTAssertEqual(ScanList.flaggedCount(needs), 4)
    }

    func testDefaultNameSortAndCuesSeverity() {
        let files = sample()
        let byName = ScanList.sorted(files, column: .name, ascending: true).map(\.name)
        XCTAssertEqual(byName, ["a.mkv", "b.mkv", "c.mkv", "d.mkv", "e.mkv"])

        let byCues = ScanList.sorted(files, column: .cues, ascending: true).map(\.status.word)
        XCTAssertEqual(byCues, ["Unreadable", "Corrupt", "Missing", "End", "Front"])

        let bySize = ScanList.sorted(files, column: .size, ascending: false).map(\.name)
        XCTAssertEqual(bySize, ["e.mkv", "d.mkv", "c.mkv", "b.mkv", "a.mkv"])
    }

    func testNameSortUsesLocalizedStandardOrder() {
        let ten = file("10.mkv", .front, size: 1)
        let two = file("2.mkv", .front, size: 1)
        let sorted = ScanList.sorted([ten, two], column: .name, ascending: true).map(\.name)
        XCTAssertEqual(sorted, ["2.mkv", "10.mkv"])
    }

    private func sample() -> [ScannedFile] {
        [
            file("a.mkv", .front, size: 10),
            file("b.mkv", .end, size: 20),
            file("c.mkv", .missing, size: 30),
            file("d.mkv", .corrupt(.dontParse), size: 40),
            file("e.mkv", .unreadable(.notEBML), size: 50)
        ]
    }

    private func file(_ name: String, _ status: CuesStatus, size: Int64) -> ScannedFile {
        ScannedFile(
            url: URL(fileURLWithPath: "/Movies/\(name)"),
            name: name,
            relativeFolder: "Movies",
            size: size,
            status: status
        )
    }
}
