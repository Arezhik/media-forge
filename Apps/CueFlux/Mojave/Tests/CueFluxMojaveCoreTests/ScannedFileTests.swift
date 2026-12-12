import XCTest
@testable import CueFluxMojaveCore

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

    func testHeaderStateAndClick() {
        let files = sample()
        var selection = ScanSelection(files: files)
        XCTAssertEqual(selection.headerState(files), .checked)
        XCTAssertFalse(selection.isChecked(files[0]))
        XCTAssertFalse(selection.isChecked(files[4]))

        selection.headerClick(files)
        XCTAssertEqual(selection.headerState(files), .unchecked)
        XCTAssertEqual(selection.checkedCount, 0)
        XCTAssertFalse(selection.isChecked(files[0]))
        XCTAssertFalse(selection.isChecked(files[4]))

        selection.headerClick(files)
        XCTAssertEqual(selection.headerState(files), .checked)
        XCTAssertEqual(selection.checkedCount, 3)
        XCTAssertTrue(selection.isChecked(files[1]))
        XCTAssertTrue(selection.isChecked(files[2]))
        XCTAssertTrue(selection.isChecked(files[3]))
        XCTAssertFalse(selection.isChecked(files[0]))
        XCTAssertFalse(selection.isChecked(files[4]))

        selection.setChecked(path: files[2].url.path, false)
        XCTAssertEqual(selection.headerState(files), .mixed)
        selection.headerClick(files)
        XCTAssertEqual(selection.headerState(files), .checked)
        XCTAssertTrue(files.filter(\.isOptimizable).allSatisfy(selection.isChecked))
        XCTAssertFalse(selection.isChecked(files[0]))
        XCTAssertFalse(selection.isChecked(files[4]))

        let unreadableOnly = [files[0], files[4]]
        var disabled = ScanSelection()
        disabled.setChecked(path: files[0].url.path, true)
        XCTAssertNil(disabled.headerState(unreadableOnly))
        XCTAssertNil(disabled.headerState([]))
        disabled.headerClick(unreadableOnly)
        XCTAssertTrue(disabled.isChecked(files[0]))
        XCTAssertFalse(disabled.isChecked(files[4]))
        XCTAssertEqual(disabled.checkedCount, 1)
    }

    func testOptimizableFilterHidesFrontAndUnreadable() {
        let files = sample()
        XCTAssertEqual(ScanList.optimizableCount(files), 3)
        XCTAssertEqual(ScanList.unreadableCount(files), 1)
        XCTAssertEqual(ScanList.filtered(files, optimizableOnly: false).map(\.name), files.map(\.name))

        let only = ScanList.filtered(files, optimizableOnly: true)
        XCTAssertEqual(only.map(\.name), ["b.mkv", "c.mkv", "d.mkv"])
        XCTAssertTrue(only.allSatisfy(\.isOptimizable))
        XCTAssertEqual(only.map(\.id), files.filter(\.isOptimizable).map(\.id))
        let checked = files.filter(\.startsChecked)
        XCTAssertFalse(checked.isEmpty)
        XCTAssertTrue(checked.allSatisfy { only.contains($0) })
        XCTAssertEqual(ScanList.optimizableCount(only), 3)
        XCTAssertEqual(ScanList.unreadableCount(only), 0)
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
