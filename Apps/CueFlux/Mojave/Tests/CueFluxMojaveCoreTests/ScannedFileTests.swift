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

    func testRunningTotalsMatchAFullCheckWalk() {
        let end = file("end.mkv", .end, size: 20)
        let missing = file("missing.mkv", .missing, size: 30)
        let front = file("front.mkv", .front, size: 10)
        let unreadable = file("unreadable.mkv", .unreadable(.notEBML), size: 50)
        var files = [end, missing, front, unreadable]
        var selection = ScanSelection()
        for item in files {
            selection.applyArriving(item, knownPaths: [], previouslyChecked: [])
        }
        assertMatchesWalk(selection, files)

        selection.setChecked(path: missing.url.path, false, size: missing.size)
        assertMatchesWalk(selection, files)
        selection.setChecked(path: missing.url.path, true, size: missing.size)
        assertMatchesWalk(selection, files)

        selection.deselectAll()
        assertMatchesWalk(selection, files)
        selection.selectAllOptimizable(files)
        assertMatchesWalk(selection, files)

        selection.noteOptimized(path: end.url.path)
        files[0] = ScannedFile(
            url: end.url,
            name: end.name,
            relativeFolder: end.relativeFolder,
            size: end.size,
            status: .front
        )
        assertMatchesWalk(selection, files)

        let known = Set(files.map(\.pathKey))
        let previous = selection.checkedPaths
        let added = file("added.mkv", .corrupt(.dontParse), size: 40)
        files.append(added)
        var rescanned = ScanSelection()
        for item in files {
            rescanned.applyArriving(item, knownPaths: known, previouslyChecked: previous)
        }
        assertMatchesWalk(rescanned, files)
        XCTAssertFalse(rescanned.isChecked(files[0]))
        XCTAssertTrue(rescanned.isChecked(missing))
        XCTAssertFalse(rescanned.isChecked(front))
        XCTAssertFalse(rescanned.isChecked(unreadable))
        XCTAssertTrue(rescanned.isChecked(added))
    }

    func testCachedScanBurstCoalescesAndFlushesFinalCounts() {
        var selection = ScanSelection()
        var files: [ScannedFile] = []
        files.reserveCapacity(1_059)
        var coalescer = RefreshCoalescer()
        var immediateRefreshes = 0
        var scheduledRefreshes = 0
        for index in 0..<1_059 {
            let status: CuesStatus = index.isMultiple(of: 50) ? .front : .end
            let item = file("title-\(index).mkv", status, size: Int64(1_000 + index))
            files.append(item)
            selection.applyArriving(item, knownPaths: [], previouslyChecked: [])
            switch coalescer.noteChange(immediate: false) {
            case .refreshNow:
                immediateRefreshes += 1
            case .alreadyScheduled:
                break
            case .schedule:
                scheduledRefreshes += 1
            }
        }
        XCTAssertEqual(immediateRefreshes, 0)
        XCTAssertEqual(scheduledRefreshes, 1)
        XCTAssertEqual(coalescer.noteChange(immediate: true), .refreshNow)
        XCTAssertFalse(coalescer.performScheduled())
        assertMatchesWalk(selection, files)
        XCTAssertEqual(selection.checkedCount, files.filter(\.isOptimizable).count)
    }

    func testNativePathKeyRoundTripsASCIIAndNonASCII() {
        let paths = [
            "/Films/plain.mkv",
            "/Films/Caf\u{00e9}.mkv",
            "/Films/Cafe\u{0301}.mkv",
            "/Films/Season 1\u{2013}2.mkv",
            "/Films/\u{65e5}\u{672c}\u{8a9e}.mkv",
        ]
        XCTAssertNotEqual(Array(paths[1].utf8), Array(paths[2].utf8))
        for path in paths {
            let key = nativePathKey(path)
            XCTAssertEqual(key, path)
            XCTAssertEqual(Array(key.utf8), Array(path.utf8))
            let file = ScannedFile(
                url: URL(fileURLWithPath: path),
                name: "clip.mkv",
                relativeFolder: "Films",
                size: 5,
                status: .end
            )
            XCTAssertEqual(nativePathKey(file.url.path), file.url.path)
            XCTAssertEqual(file.pathKey, nativePathKey(file.url.path))
            var selection = ScanSelection()
            selection.applyArriving(file, knownPaths: [], previouslyChecked: [])
            XCTAssertTrue(selection.isChecked(file))
            XCTAssertTrue(selection.checkedPaths.contains(file.pathKey))
            XCTAssertEqual(selection.checkedBytes, 5)
            XCTAssertEqual(selection.checkedCount, 1)
        }
    }

    private func assertMatchesWalk(
        _ selection: ScanSelection,
        _ files: [ScannedFile],
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let checked = files.filter { selection.isChecked($0) }
        XCTAssertEqual(selection.checkedCount, checked.count, file: file, line: line)
        XCTAssertEqual(selection.checkedBytes, checked.reduce(Int64(0)) { $0 + $1.size }, file: file, line: line)
        XCTAssertEqual(selection.optimizableCount, files.filter(\.isOptimizable).count, file: file, line: line)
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
