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
        let original = sample()
        var selection = ScanSelection()
        assertTotals(selection, [])

        var known: Set<String> = []
        var previous: Set<String> = []
        for file in original {
            selection.applyArriving(file, knownPaths: known, previouslyChecked: previous)
            assertTotals(selection, original.prefix(through: original.firstIndex(where: { $0.id == file.id }) ?? 0).map { $0 })
        }
        assertTotals(selection, original)

        selection.setChecked(path: original[1].url.path, false)
        assertTotals(selection, original)
        selection.setChecked(original[2], false)
        assertTotals(selection, original)
        selection.setChecked(original[2], true)
        assertTotals(selection, original)

        selection.selectAllOptimizable(original)
        assertTotals(selection, original)
        selection.deselectAll()
        assertTotals(selection, original)
        selection.selectAllOptimizable(original)
        assertTotals(selection, original)

        selection.noteOptimized(path: original[1].url.path)
        var optimized = original
        optimized[1].status = .front
        assertTotals(selection, optimized)

        known = Set(optimized.map(\.id))
        previous = selection.checkedPaths
        var rescanned = ScanSelection()
        assertTotals(rescanned, [])
        for file in optimized {
            rescanned.applyArriving(file, knownPaths: known, previouslyChecked: previous)
        }
        assertTotals(rescanned, optimized)
        XCTAssertFalse(rescanned.isChecked(optimized[1]))
        XCTAssertTrue(rescanned.isChecked(optimized[2]))
        XCTAssertTrue(rescanned.isChecked(optimized[3]))
        XCTAssertFalse(rescanned.hasUncheckedOptimizable)
    }

    func testCachedScanBurstCoalescesAndCompletionFlushesFinalCounts() {
        var coalescer = ScanRefreshCoalescer()
        var selection = ScanSelection()
        let start = Date(timeIntervalSinceReferenceDate: 8_000)
        coalescer.noteImmediatePublish(at: start)

        let total = 1_059
        var files: [ScannedFile] = []
        files.reserveCapacity(total)
        var immediate = 0
        var scheduled = 0
        var skipped = 0
        for index in 0..<total {
            let row = file("cached-\(index).mkv", .end, size: Int64(index + 1))
            files.append(row)
            selection.applyArriving(row, knownPaths: [], previouslyChecked: [])
            switch coalescer.receive(.incremental, at: start) {
            case .publish:
                immediate += 1
            case .schedule:
                scheduled += 1
            case .skip:
                skipped += 1
            }
        }

        XCTAssertEqual(immediate, 0)
        XCTAssertEqual(scheduled, 1)
        XCTAssertEqual(skipped, total - 1)
        XCTAssertLessThan(immediate + scheduled, 10)

        var flushed = false
        if case .publish = coalescer.flushed(at: start.addingTimeInterval(0.1)) {
            flushed = true
        }
        XCTAssertTrue(flushed)
        assertTotals(selection, files)

        let extra = file("cached-after-flush.mkv", .missing, size: 7)
        files.append(extra)
        selection.applyArriving(extra, knownPaths: [], previouslyChecked: [])
        XCTAssertEqual(coalescer.receive(.incremental, at: start.addingTimeInterval(0.1)), .schedule(after: 0.1))

        XCTAssertEqual(coalescer.receive(.terminal, at: start.addingTimeInterval(0.101)), .publish)
        XCTAssertEqual(coalescer.flushed(at: start.addingTimeInterval(0.3)), .skip)
        assertTotals(selection, files)
        XCTAssertEqual(selection.checkedCount, total + 1)
        XCTAssertEqual(selection.optimizableCount, total + 1)
    }

    func testNativePathKeyRoundTripsASCIIAndUnicode() {
        let paths = [
            "/Movies/plain.mkv",
            "/Movies/caf\u{00E9}.mkv",
            "/Movies/cafe\u{0301}.mkv",
            "/Movies/Season 1 \u{2013} Episode 2.mkv",
            "/Movies/\u{00C5}ngstr\u{00F6}m.mkv",
            "/Films/\u{65E5}\u{672C}\u{8A9E}/\u{30D5}\u{30A1}\u{30A4}\u{30EB}.mkv"
        ]
        XCTAssertEqual(paths[1], paths[2])
        XCTAssertNotEqual(Array(paths[1].utf8), Array(paths[2].utf8))
        for path in paths {
            let key = nativePathKey(path)
            XCTAssertEqual(key, path)
            XCTAssertEqual(Array(key.utf8), Array(path.utf8))
            XCTAssertTrue(key.isContiguousUTF8, path)
            let keys: Set<String> = [key]
            XCTAssertTrue(keys.contains(nativePathKey(path)))
            let file = ScannedFile(
                url: URL(fileURLWithPath: path),
                name: "clip.mkv",
                relativeFolder: "Movies",
                size: 12,
                status: .end
            )
            let selection = ScanSelection(files: [file])
            XCTAssertTrue(selection.isChecked(file))
            XCTAssertTrue(selection.checkedPaths.contains(file.id))
            XCTAssertEqual(selection.checkedBytes, 12)
        }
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

    private func assertTotals(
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
