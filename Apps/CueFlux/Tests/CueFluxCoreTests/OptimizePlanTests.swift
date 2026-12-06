import XCTest
@testable import CueFluxCore

final class OptimizePlanTests: XCTestCase {
    func testSpaceCheckAddsHeadroomAndMargin() {
        let needed = OptimizeSpace.bytesNeeded(largestFile: 1_000)
        XCTAssertEqual(needed, 1_050 + OptimizeSpace.marginBytes)
        XCTAssertTrue(OptimizeSpace.isEnough(freeBytes: needed, largestFile: 1_000))
        XCTAssertFalse(OptimizeSpace.isEnough(freeBytes: needed - 1, largestFile: 1_000))
        XCTAssertEqual(OptimizeSpace.shortfall(freeBytes: 100, largestFile: 1_000), needed - 100)
        XCTAssertEqual(OptimizeSpace.bytesNeeded(largestFile: 0), OptimizeSpace.marginBytes)
        XCTAssertEqual(OptimizeSpace.about(1_000), "1.0 KB")
        XCTAssertEqual(OptimizeSpace.about(13_600_000_000), "13.6 GB")
    }

    func testCheckboxRulesKeepChecksAcrossRescan() {
        let end = file("a.mkv", .end)
        let missing = file("b.mkv", .missing)
        var selection = ScanSelection(files: [end, missing])
        selection.setChecked(path: missing.url.path, false)
        let known = Set([end.url.path, missing.url.path])
        let previous = selection.checkedPaths

        var next = ScanSelection()
        let stillEnd = file("a.mkv", .end)
        let stillMissing = file("b.mkv", .missing)
        let added = file("c.mkv", .corrupt(.dontParse))
        let becameFront = file("d.mkv", .front)
        for item in [stillEnd, stillMissing, added, becameFront] {
            next.applyArriving(item, knownPaths: known.union([becameFront.url.path]), previouslyChecked: previous)
        }
        // d was not in the previous scan. It is front, so it stays unchecked.
        XCTAssertTrue(next.isChecked(stillEnd))
        XCTAssertFalse(next.isChecked(stillMissing))
        XCTAssertTrue(next.isChecked(added))
        XCTAssertFalse(next.isChecked(becameFront))

        next.noteOptimized(path: stillEnd.url.path)
        XCTAssertFalse(next.isChecked(stillEnd))
        next.setChecked(path: added.url.path, true)
        XCTAssertTrue(next.isChecked(added))

        next.toggleHighlighted([stillMissing, becameFront, added])
        XCTAssertTrue(next.isChecked(stillMissing))
        XCTAssertFalse(next.isChecked(becameFront))
        next.toggleHighlighted([stillMissing])
        XCTAssertFalse(next.isChecked(stillMissing))
    }

    func testKnownFrontRowIsClearedOnRescan() {
        let end = file("a.mkv", .end)
        let selection = ScanSelection(files: [end])
        var next = ScanSelection()
        let front = file("a.mkv", .front)
        next.applyArriving(front, knownPaths: [end.url.path], previouslyChecked: selection.checkedPaths)
        XCTAssertFalse(next.isChecked(front))
        XCTAssertFalse(OptimizeInteraction.checkboxEnabled(file: front, scanning: false, optimizing: false))
        XCTAssertFalse(OptimizeInteraction.checkboxEnabled(file: end, scanning: true, optimizing: false))
        XCTAssertTrue(OptimizeInteraction.checkboxEnabled(file: end, scanning: false, optimizing: false))
        XCTAssertEqual(
            CheckboxHelp.disabledReason(.front),
            "Cues are already at the front. Nothing to optimize."
        )
    }

    func testFooterAndFailureCopy() {
        let all = ResultsFooterText.summary(total: 14, flagged: 7, checked: 5, checkedSize: "59.9 GB", filter: .allFiles)
        XCTAssertEqual(all, "14 files · 7 need optimization · 5 checked · 59.9 GB")
        let filtered = ResultsFooterText.summary(total: 14, flagged: 7, checked: 0, checkedSize: "", filter: .needsOptimization)
        XCTAssertEqual(filtered, "7 of 14 files need optimization")
        XCTAssertEqual(OptimizeFailure.mkclean(code: 2).tag, "mkclean error")
        XCTAssertTrue(OptimizeFailure.verify("Cues not at front").detail.contains("Cues not at front"))
        XCTAssertEqual(NoTrashNote.title(drives: ["PlexMedia"]), "“PlexMedia” has no Trash.")
        XCTAssertEqual(NoTrashNote.title(drives: ["PlexMedia", "Archive"]), "“PlexMedia” and “Archive” have no Trash.")
        XCTAssertEqual(NoTrashNote.title(drives: ["A", "B", "C"]), "3 drives have no Trash.")
        let prompt = OptimizeQuitPrompt.make(fileName: "Show.mkv", stopAlreadyPending: false)
        XCTAssertEqual(prompt.title, "Optimizing is in progress")
        XCTAssertEqual(OptimizeQuitPrompt.buttons, ["Finish Current File", "Quit", "Cancel"])
        XCTAssertTrue(prompt.message.contains("optimizing “Show.mkv”"))
        let pending = OptimizeQuitPrompt.make(fileName: "Show.mkv", stopAlreadyPending: true)
        XCTAssertTrue(pending.message.contains("finishing “Show.mkv”, then stopping"))
    }

    func testSheetCases() {
        let big = file("big.mkv", .end, size: 1_000)
        let small = file("small.mkv", .missing, size: 100, folder: "/Volumes/Archive")
        let room = OptimizeSpace.bytesNeeded(largestFile: 1_000)
        let plenty = DriveSnapshot(key: "plex", name: "PlexMedia", hasTrash: false, freeBytes: room)
        let archive = DriveSnapshot(key: "archive", name: "Archive", hasTrash: true, freeBytes: room)

        let originals = OptimizeSheetBuilder.content(files: [big], moveOriginalsToTrash: false) { _ in plenty }
        XCTAssertEqual(originals.title, "Optimize “big.mkv”?")
        XCTAssertEqual(originals.confirmTitle, "Optimize 1 File")
        XCTAssertFalse(originals.blocked)
        XCTAssertFalse(originals.showTrashWarning)
        XCTAssertTrue(originals.showPlexFootnote)
        XCTAssertEqual(originals.drives.first?.originalsTitle, OptimizeSheetContent.originalsTitle)
        XCTAssertEqual(originals.drives.first?.neededBytes, OptimizeSpace.bytesNeeded(largestFile: 1_000))

        let trash = OptimizeSheetBuilder.content(files: [big], moveOriginalsToTrash: true) { _ in
            DriveSnapshot(key: "plex", name: "PlexMedia", hasTrash: true, freeBytes: room)
        }
        XCTAssertTrue(trash.showTrashWarning)
        XCTAssertFalse(trash.showPlexFootnote)
        XCTAssertEqual(trash.drives.first?.originalsTitle, OptimizeSheetContent.trashTitle)

        let noTrash = OptimizeSheetBuilder.content(files: [big], moveOriginalsToTrash: true) { _ in plenty }
        XCTAssertFalse(noTrash.showTrashWarning)
        XCTAssertTrue(noTrash.showPlexFootnote)
        XCTAssertTrue(noTrash.drives.first?.originalsCaption.contains("has no Trash") == true)

        let mixed = OptimizeSheetBuilder.content(files: [big, small], moveOriginalsToTrash: true) { url in
            url.path.hasPrefix("/Volumes/Archive") ? archive : plenty
        }
        XCTAssertEqual(mixed.fileCount, 2)
        XCTAssertEqual(mixed.title, "Optimize 2 Files?")
        XCTAssertTrue(mixed.showTrashWarning)
        XCTAssertTrue(mixed.showPlexFootnote)
        XCTAssertEqual(mixed.drives.count, 2)

        let low = OptimizeSheetBuilder.content(files: [big], moveOriginalsToTrash: false) { _ in
            DriveSnapshot(key: "hd", name: "Macintosh HD", hasTrash: true, freeBytes: 10)
        }
        XCTAssertTrue(low.blocked)
        XCTAssertNil(low.drives.first?.spaceCopy)
        let shortfall = OptimizeSpace.shortfall(freeBytes: 10, largestFile: 1_000)
        XCTAssertEqual(
            low.spaceError,
            "Free up about \(OptimizeSpace.about(shortfall)) on “Macintosh HD”, or check fewer or smaller files."
        )

        let zero = OptimizeSheetBuilder.content(files: [big], moveOriginalsToTrash: false) { _ in
            DriveSnapshot(key: "hd", name: "Macintosh HD", hasTrash: true, freeBytes: 0)
        }
        XCTAssertTrue(zero.blocked)
        XCTAssertNotNil(zero.spaceError)
    }

    func testVolumeFreeSpacePrefersAUsableCapacityKey() {
        XCTAssertEqual(VolumeFreeSpace.choose(important: 0, available: 500, statfs: 10), 500)
        XCTAssertEqual(VolumeFreeSpace.choose(important: 800, available: 500, statfs: 10), 800)
        XCTAssertEqual(VolumeFreeSpace.choose(important: 40, available: 90, statfs: 1), 90)
        XCTAssertEqual(VolumeFreeSpace.choose(important: nil, available: nil, statfs: 0), 0)
        XCTAssertEqual(VolumeFreeSpace.choose(important: 0, available: 0, statfs: 0), 0)
        XCTAssertNil(VolumeFreeSpace.choose(important: 0, available: 0, statfs: nil))
        XCTAssertNil(VolumeFreeSpace.choose(important: nil, available: nil, statfs: nil))
        XCTAssertEqual(VolumeFreeSpace.statfsProduct(blockSize: 4096, availableBlocks: 10), 40_960)
        XCTAssertEqual(VolumeFreeSpace.statfsProduct(blockSize: 4096, availableBlocks: 0), 0)
        XCTAssertEqual(
            VolumeFreeSpace.logLine(volume: "PlexMedia", important: 0, available: 500, statfs: nil, chosen: 500),
            "Free space “PlexMedia” important=0 available=500 statfs=missing chosen=500"
        )
    }

    func testUnknownFreeSpaceDoesNotBlockTheSheet() {
        let big = file("big.mkv", .end, size: 1_000)
        let unknown = OptimizeSheetBuilder.content(files: [big], moveOriginalsToTrash: false) { _ in
            DriveSnapshot(key: "plex", name: "PlexMedia", hasTrash: false, freeBytes: nil)
        }
        XCTAssertFalse(unknown.blocked)
        XCTAssertNil(unknown.spaceError)
        XCTAssertEqual(unknown.drives.first?.spaceCopy, "Free space unknown")
        XCTAssertEqual(unknown.drives.first?.spaceCopy, OptimizeSheetContent.freeSpaceUnknown)
    }

    private func file(_ name: String, _ status: CuesStatus, size: Int64 = 10, folder: String = "/Volumes/Plex") -> ScannedFile {
        ScannedFile(
            url: URL(fileURLWithPath: "\(folder)/\(name)"),
            name: name,
            relativeFolder: "Movies",
            size: size,
            status: status
        )
    }
}
