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

    func testHeaderToggleAndEmptyCopy() {
        XCTAssertEqual(HeaderCheckCopy.label, "Include all optimizable files")
        XCTAssertEqual(HeaderCheckCopy.value(.checked), "checked")
        XCTAssertEqual(HeaderCheckCopy.value(.unchecked), "unchecked")
        XCTAssertEqual(HeaderCheckCopy.value(.mixed), "mixed")
        XCTAssertEqual(HeaderCheckCopy.value(nil), "not available")
        XCTAssertEqual(HeaderCheckCopy.disabledHint, "Available when a scan has optimizable files.")

        XCTAssertTrue(NothingToOptimize.isShown(optimizableOnly: true, scanning: false, totalRows: 5, visibleRows: 0))
        XCTAssertFalse(NothingToOptimize.isShown(optimizableOnly: false, scanning: false, totalRows: 5, visibleRows: 0))
        XCTAssertFalse(NothingToOptimize.isShown(optimizableOnly: true, scanning: true, totalRows: 5, visibleRows: 0))
        XCTAssertFalse(NothingToOptimize.isShown(optimizableOnly: true, scanning: false, totalRows: 0, visibleRows: 0))
        XCTAssertFalse(NothingToOptimize.isShown(optimizableOnly: true, scanning: false, totalRows: 5, visibleRows: 1))
        XCTAssertFalse(NothingToOptimize.isShown(optimizableOnly: true, scanning: false, totalRows: 0, visibleRows: 1))
        XCTAssertEqual(NothingToOptimize.title, "Nothing to Optimize")
        XCTAssertEqual(NothingToOptimize.body, "Every readable file in this folder already has its Cues at the front.")
        XCTAssertNil(NothingToOptimize.hiddenUnreadable(count: 0))
        XCTAssertEqual(
            NothingToOptimize.hiddenUnreadable(count: 1),
            "1 unreadable file is hidden while Filter Optimizable is on."
        )
        XCTAssertEqual(
            NothingToOptimize.hiddenUnreadable(count: 3),
            "3 unreadable files are hidden while Filter Optimizable is on."
        )
        XCTAssertEqual(NothingToOptimize.showAllTitle, "Show All Files")

        XCTAssertEqual(
            OptimizableToggleCopy.help(optimizableOnly: false, visible: 6, total: 14),
            "Show only files that need optimizing. 6 of 14 files."
        )
        XCTAssertEqual(
            OptimizableToggleCopy.help(optimizableOnly: true, visible: 6, total: 14),
            "Showing only files that need optimizing. 6 of 14 files. Click to show all."
        )
        XCTAssertEqual(
            OptimizableToggleCopy.announcement(optimizableOnly: true, visible: 6, total: 14),
            "Showing 6 of 14 files"
        )
        XCTAssertEqual(
            OptimizableToggleCopy.announcement(optimizableOnly: false, visible: 6, total: 14),
            "Showing all 14 files"
        )
        XCTAssertEqual(OptimizableToggleCopy.voiceOverValue(on: true, enabled: true), "on")
        XCTAssertEqual(OptimizableToggleCopy.voiceOverValue(on: false, enabled: true), "off")
        XCTAssertEqual(OptimizableToggleCopy.voiceOverValue(on: true, enabled: false), "not available")
        XCTAssertEqual(OptimizableToggleCopy.voiceOverValue(on: false, enabled: false), "not available")
        XCTAssertEqual(OptimizableToggleCopy.hint, "When on, the table lists only files that need optimization.")
        XCTAssertEqual(OptimizableToggleCopy.disabledHint, "Scan a folder first.")
    }

    func testFooterAndFailureCopy() {
        XCTAssertEqual(
            ResultsFooterText.summary(total: 14, optimizable: 6, unreadable: 1, checked: 5, checkedSize: "59.9 GB", optimizableOnly: false),
            "14 files · 6 optimizable · 1 unreadable · 5 checked · 59.9 GB"
        )
        XCTAssertEqual(
            ResultsFooterText.summary(total: 14, optimizable: 6, unreadable: 1, checked: 5, checkedSize: "59.9 GB", optimizableOnly: true),
            "6 of 14 files optimizable · 1 unreadable hidden · 5 checked · 59.9 GB"
        )
        XCTAssertEqual(
            ResultsFooterText.summary(total: 14, optimizable: 6, unreadable: 0, checked: 0, checkedSize: "", optimizableOnly: false),
            "14 files · 6 optimizable"
        )
        XCTAssertEqual(
            ResultsFooterText.summary(total: 5, optimizable: 0, unreadable: 1, checked: 0, checkedSize: "", optimizableOnly: true),
            "0 of 5 files optimizable · 1 unreadable hidden"
        )
        XCTAssertEqual(
            ResultsFooterText.summary(total: 1, optimizable: 1, unreadable: 0, checked: 0, checkedSize: "", optimizableOnly: false),
            "1 file · 1 optimizable"
        )
        XCTAssertEqual(
            ResultsFooterText.summary(total: 1, optimizable: 1, unreadable: 0, checked: 0, checkedSize: "", optimizableOnly: true),
            "1 of 1 file optimizable"
        )
        XCTAssertEqual(OptimizeFailure.mkclean(code: 2).tag, "mkclean error")
        XCTAssertTrue(OptimizeFailure.verify("Cues not at front").detail.contains("Cues not at front"))
        XCTAssertEqual(NoTrashNote.title(drives: ["PlexMedia"]), "“PlexMedia” has no Trash.")
        XCTAssertEqual(NoTrashNote.title(drives: ["PlexMedia", "Archive"]), "“PlexMedia” and “Archive” have no Trash.")
        XCTAssertEqual(NoTrashNote.title(drives: ["A", "B", "C"]), "3 drives have no Trash.")
        XCTAssertEqual(
            NoTrashNote.detail,
            "Originals will go to the Originals folder next to each file, even though Originals is set to Trash."
        )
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

        let originals = OptimizeSheetBuilder.content(files: [big], originals: .folder) { _ in plenty }
        XCTAssertEqual(originals.title, "Optimize “big.mkv”?")
        XCTAssertEqual(originals.confirmTitle, "Optimize 1 File")
        XCTAssertFalse(originals.blocked)
        XCTAssertFalse(originals.isReplace)
        XCTAssertFalse(originals.showReplaceWarning)
        XCTAssertFalse(originals.showTrashWarning)
        XCTAssertTrue(originals.showPlexFootnote)
        XCTAssertEqual(originals.drives.first?.originalsTitle, OptimizeSheetContent.originalsTitle)
        XCTAssertEqual(originals.drives.first?.neededBytes, OptimizeSpace.bytesNeeded(largestFile: 1_000))

        let trash = OptimizeSheetBuilder.content(files: [big], originals: .trash) { _ in
            DriveSnapshot(key: "plex", name: "PlexMedia", hasTrash: true, freeBytes: room)
        }
        XCTAssertFalse(trash.isReplace)
        XCTAssertFalse(trash.showReplaceWarning)
        XCTAssertTrue(trash.showTrashWarning)
        XCTAssertFalse(trash.showPlexFootnote)
        XCTAssertEqual(trash.drives.first?.originalsTitle, OptimizeSheetContent.trashTitle)

        let noTrash = OptimizeSheetBuilder.content(files: [big], originals: .trash) { _ in plenty }
        XCTAssertFalse(noTrash.showTrashWarning)
        XCTAssertTrue(noTrash.showPlexFootnote)
        XCTAssertEqual(
            noTrash.drives.first?.originalsCaption,
            "“PlexMedia” has no Trash, so originals go to Originals even though Originals is set to Trash."
        )

        let mixed = OptimizeSheetBuilder.content(files: [big, small], originals: .trash) { url in
            url.path.hasPrefix("/Volumes/Archive") ? archive : plenty
        }
        XCTAssertEqual(mixed.fileCount, 2)
        XCTAssertEqual(mixed.title, "Optimize 2 Files?")
        XCTAssertTrue(mixed.showTrashWarning)
        XCTAssertTrue(mixed.showPlexFootnote)
        XCTAssertEqual(mixed.drives.count, 2)

        let low = OptimizeSheetBuilder.content(files: [big], originals: .folder) { _ in
            DriveSnapshot(key: "hd", name: "Macintosh HD", hasTrash: true, freeBytes: 10)
        }
        XCTAssertTrue(low.blocked)
        XCTAssertNil(low.drives.first?.spaceCopy)
        let shortfall = OptimizeSpace.shortfall(freeBytes: 10, largestFile: 1_000)
        XCTAssertEqual(
            low.spaceError,
            "Free up about \(OptimizeSpace.about(shortfall)) on “Macintosh HD”, or check fewer or smaller files."
        )

        let zero = OptimizeSheetBuilder.content(files: [big], originals: .folder) { _ in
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
        let unknown = OptimizeSheetBuilder.content(files: [big], originals: .folder) { _ in
            DriveSnapshot(key: "plex", name: "PlexMedia", hasTrash: false, freeBytes: nil)
        }
        XCTAssertFalse(unknown.blocked)
        XCTAssertNil(unknown.spaceError)
        XCTAssertEqual(unknown.drives.first?.spaceCopy, "Free space unknown")
        XCTAssertEqual(unknown.drives.first?.spaceCopy, OptimizeSheetContent.freeSpaceUnknown)
    }

    func testOriginalsModeMigrationNeverChoosesReplace() {
        XCTAssertEqual(OriginalsMode.defaultsKey, "originalsMode")
        XCTAssertEqual(OriginalsMode.legacyTrashKey, "moveOriginalsToTrash")
        XCTAssertEqual(OriginalsMode.migrated(newRaw: "folder", oldTrashFlag: true), .folder)
        XCTAssertEqual(OriginalsMode.migrated(newRaw: "trash", oldTrashFlag: false), .trash)
        XCTAssertEqual(OriginalsMode.migrated(newRaw: "replace", oldTrashFlag: false), .replace)
        XCTAssertEqual(OriginalsMode.migrated(newRaw: nil, oldTrashFlag: true), .trash)
        XCTAssertEqual(OriginalsMode.migrated(newRaw: nil, oldTrashFlag: false), .folder)
        XCTAssertEqual(OriginalsMode.migrated(newRaw: nil, oldTrashFlag: nil), .folder)
        XCTAssertEqual(OriginalsMode.migrated(newRaw: "nope", oldTrashFlag: true), .folder)
        XCTAssertEqual(OriginalsMode.migrated(newRaw: "nope", oldTrashFlag: false), .folder)
        XCTAssertEqual(OriginalsMode.migrated(newRaw: "nope", oldTrashFlag: nil), .folder)
        XCTAssertEqual(OriginalsMode.migrated(newRaw: "", oldTrashFlag: true), .folder)
        XCTAssertNotEqual(OriginalsMode.migrated(newRaw: nil, oldTrashFlag: true), .replace)
        XCTAssertNotEqual(OriginalsMode.migrated(newRaw: "garbage", oldTrashFlag: nil), .replace)
        XCTAssertEqual(OriginalsMode.folder.summaryText, "Originals folder")
        XCTAssertEqual(OriginalsMode.trash.summaryText, "Trash")
        XCTAssertEqual(OriginalsMode.replace.summaryText, "Replace in place")
        XCTAssertEqual(
            OptimizeOutcomeCopy.successDetail(
                movedToTrash: true,
                usedOriginals: true,
                replaced: true,
                anotherFolderRoot: "X"
            ),
            "Originals are in X, with the same subfolders."
        )
        let unavailable = OptimizeFailure.anotherFolderUnavailable(displayName: "Parked")
        XCTAssertEqual(unavailable.tag, OptimizeFailureTag.replace)
        XCTAssertEqual(
            unavailable.detail,
            "“Parked” isn’t available. The original wasn’t changed and the copy was deleted. Reconnect and try again. Later files fail the same way."
        )
        let failedMove = OptimizeFailure.anotherFolderMoveFailed(displayName: "Parked", reason: "disk locked")
        XCTAssertEqual(failedMove.tag, OptimizeFailureTag.replace)
        XCTAssertEqual(
            failedMove.detail,
            "The original couldn’t be moved to “Parked”: disk locked. Nothing was replaced and the copy was deleted."
        )
        XCTAssertEqual(
            OptimizeOutcomeCopy.successDetail(movedToTrash: false, usedOriginals: false, replaced: true),
            "Optimized files replaced the originals. No backup was kept."
        )
        XCTAssertEqual(
            OptimizeOutcomeCopy.successDetail(movedToTrash: false, usedOriginals: false),
            "Originals are in an Originals folder next to each file."
        )
    }

    func testReplaceSheetWarnsAndDropsThePlexFootnote() {
        let big = file("big.mkv", .end, size: 1_000)
        let small = file("small.mkv", .missing, size: 100, folder: "/Volumes/Archive")
        let room = OptimizeSpace.bytesNeeded(largestFile: 1_000)
        let plenty = DriveSnapshot(key: "plex", name: "PlexMedia", hasTrash: false, freeBytes: room)
        let archive = DriveSnapshot(key: "archive", name: "Archive", hasTrash: true, freeBytes: room)
        let sheet = OptimizeSheetBuilder.content(files: [big, small], originals: .replace) { url in
            url.path.hasPrefix("/Volumes/Archive") ? archive : plenty
        }
        XCTAssertTrue(sheet.isReplace)
        XCTAssertTrue(sheet.showReplaceWarning)
        XCTAssertFalse(sheet.showPlexFootnote)
        XCTAssertFalse(sheet.showTrashWarning)
        XCTAssertEqual(sheet.title, "Optimize 2 Files?")
        XCTAssertEqual(sheet.confirmTitle, "Replace 2 Files")
        XCTAssertEqual(sheet.drives.map(\.originalsTitle), [OptimizeSheetContent.replaceTitle, OptimizeSheetContent.replaceTitle])
        XCTAssertEqual(sheet.drives.map(\.originalsCaption), [OptimizeSheetContent.replaceCaption, OptimizeSheetContent.replaceCaption])
        XCTAssertTrue(OptimizeSheetContent.replaceWarning.hasPrefix("**No backup is kept.**"))

        let one = OptimizeSheetBuilder.content(files: [big], originals: .replace) { _ in plenty }
        XCTAssertEqual(one.title, "Optimize “big.mkv”?")
        XCTAssertEqual(one.confirmTitle, "Replace 1 File")
        XCTAssertTrue(one.isReplace)
        XCTAssertTrue(one.showReplaceWarning)
        XCTAssertFalse(one.showTrashWarning)
        XCTAssertFalse(one.showPlexFootnote)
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
