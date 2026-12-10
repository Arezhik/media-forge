import XCTest
@testable import CueFluxMojaveCore

final class AnotherFolderSheetTests: XCTestCase {
    func testBlockedCasesUseTheTableCopyInOrder() {
        let chosen = URL(fileURLWithPath: "/Volumes/Archive/Plex Archive")
        let scanned = URL(fileURLWithPath: "/Volumes/Media/MOVIES")
        let inside = URL(fileURLWithPath: "/Volumes/Media/MOVIES/Extras")
        let snapshot = AnotherFolderDestinationSnapshot(
            displayName: "Extras",
            driveDisplayName: "Media",
            freeBytes: 10
        )
        let source = AnotherFolderSourceDrive(
            volumeID: "media",
            name: "Media",
            neededBytes: 80,
            freeBytes: 10,
            freeKnown: true
        )
        let files = [
            AnotherFolderCheckedFile(url: URL(fileURLWithPath: "/Volumes/Other/MOVIES/a.mkv"), size: 50_000)
        ]

        let noFolder = sheet(
            status: .noFolder,
            chosen: nil,
            scanned: scanned,
            destination: nil,
            files: files,
            source: [source]
        )
        XCTAssertEqual(noFolder.originals.value, "No folder chosen")
        XCTAssertEqual(noFolder.originals.captionLine1, "Originals need a destination.")
        XCTAssertEqual(noFolder.originals.captionLine2, "Set in Preferences.")
        XCTAssertEqual(noFolder.originals.linkTitle, AnotherFolderSheet.chooseLink)
        XCTAssertTrue(noFolder.originals.isRed)
        XCTAssertEqual(
            noFolder.blockedNote,
            "**No folder is chosen for originals.** Choose one in Preferences, or select a different Originals option. No files were changed."
        )
        XCTAssertTrue(noFolder.blocked)
        XCTAssertNil(noFolder.destinationSpace)
        XCTAssertNil(noFolder.destinationRoot)
        XCTAssertEqual(noFolder.sourceDrives, [source])

        let unavailable = sheet(
            status: .unavailable(name: "Plex Archive"),
            chosen: chosen,
            scanned: scanned,
            destination: nil,
            files: files,
            source: [source]
        )
        XCTAssertEqual(unavailable.originals.value, "Folder not available")
        XCTAssertEqual(unavailable.originals.captionLine1, chosen.path)
        XCTAssertEqual(unavailable.originals.captionLine2, "Set in Preferences.")
        XCTAssertEqual(unavailable.originals.linkTitle, AnotherFolderSheet.changeLink)
        XCTAssertEqual(
            unavailable.blockedNote,
            "**“Plex Archive” isn’t available.** Connect the drive or choose another folder for originals. No files were changed."
        )
        XCTAssertNil(unavailable.destinationSpace)
        XCTAssertEqual(unavailable.sourceDrives, [source])

        let insideState = sheet(
            status: .inside,
            chosen: inside,
            scanned: scanned,
            destination: snapshot,
            files: files,
            source: [source]
        )
        XCTAssertEqual(insideState.originals.value, "Folder not allowed")
        XCTAssertEqual(insideState.originals.captionLine1, inside.path)
        XCTAssertEqual(insideState.originals.captionLine2, "")
        XCTAssertEqual(insideState.originals.linkTitle, AnotherFolderSheet.changeLink)
        XCTAssertEqual(
            insideState.blockedNote,
            "**“Extras” is inside the scanned folder.** Originals can’t go there, because they could be scanned again. Choose a folder outside “MOVIES”. No files were changed."
        )
        XCTAssertNil(insideState.destinationSpace)

        let isScanned = sheet(
            status: .isScanned,
            chosen: scanned,
            scanned: scanned,
            destination: nil,
            files: files,
            source: [source]
        )
        XCTAssertEqual(isScanned.originals.captionLine1, scanned.path)
        XCTAssertEqual(
            isScanned.blockedNote,
            "**“MOVIES” is the scanned folder.** Originals can’t go there, because they could be scanned again. Choose a different folder. No files were changed."
        )

        let parent = URL(fileURLWithPath: "/Volumes/Media")
        let parentState = sheet(
            status: .parentOfScanned,
            chosen: parent,
            scanned: scanned,
            destination: nil,
            files: files,
            source: [source]
        )
        XCTAssertEqual(parentState.originals.captionLine1, parent.path)
        XCTAssertEqual(
            parentState.blockedNote,
            "**Originals would land in “MOVIES” itself.** They keep the scanned folder’s name, so they would sit next to the optimized files. Choose a different folder. No files were changed."
        )

        let locked = sheet(
            status: .notWritable(name: "Plex Archive"),
            chosen: chosen,
            scanned: scanned,
            destination: nil,
            files: files,
            source: [source]
        )
        XCTAssertEqual(locked.originals.value, "Folder not writable")
        XCTAssertEqual(locked.originals.captionLine1, chosen.path)
        XCTAssertEqual(locked.originals.captionLine2, "")
        XCTAssertEqual(
            locked.blockedNote,
            "**“Plex Archive” can’t be written to.** Check its permissions or choose another folder for originals. No files were changed."
        )

        let values = [
            noFolder.originals.value,
            unavailable.originals.value,
            insideState.originals.value,
            isScanned.originals.value,
            parentState.originals.value,
            locked.originals.value
        ]
        XCTAssertEqual(
            values,
            [
                "No folder chosen",
                "Folder not available",
                "Folder not allowed",
                "Folder not allowed",
                "Folder not allowed",
                "Folder not writable"
            ]
        )
        for state in [noFolder, unavailable, insideState, isScanned, parentState, locked] {
            XCTAssertTrue(state.blocked)
            XCTAssertTrue(state.originals.isRed)
            XCTAssertNil(state.destinationSpace)
            XCTAssertEqual(state.sourceDrives.map(\.neededBytes), [80])
        }
    }

    func testReadyCopyKeepsSubfoldersAndNamesTheFolder() {
        let root = URL(fileURLWithPath: "/Volumes/Archive/Plex Archive/MOVIES")
        let state = ready(
            files: [AnotherFolderCheckedFile(url: URL(fileURLWithPath: "/Volumes/Archive/MOVIES/a.mkv"), size: 1_000)],
            root: root,
            free: 5_000_000_000_000
        )
        XCTAssertEqual(state.originals.value, "Moved to “Plex Archive” on “Archive”")
        XCTAssertEqual(state.originals.captionLine1, root.path)
        XCTAssertEqual(state.originals.captionLine2, "Subfolders are kept. Set in Preferences.")
        XCTAssertEqual(state.originals.linkTitle, AnotherFolderSheet.changeLink)
        XCTAssertFalse(state.originals.isRed)
        XCTAssertFalse(state.blocked)
        XCTAssertNil(state.blockedNote)
        XCTAssertNil(state.destinationSpace)
        XCTAssertEqual(state.destinationRoot, root.path)
        XCTAssertFalse(state.destinationRoot?.contains("~") == true)
    }

    func testDifferentDriveGetsItsOwnSpaceLine() {
        let file = AnotherFolderCheckedFile(url: URL(fileURLWithPath: "/Volumes/Media/MOVIES/a.mkv"), size: 4_000)
        let other = AnotherFolderCheckedFile(url: URL(fileURLWithPath: "/Volumes/Media/MOVIES/b.mkv"), size: 6_000)
        let source = AnotherFolderSourceDrive(
            volumeID: "media",
            name: "Media",
            neededBytes: 111,
            freeBytes: 9_000_000_000_000,
            freeKnown: true
        )
        let free: Int64 = 1_800_000_000_000
        let state = ready(files: [file, other], root: destinationRoot, free: free, source: [source])
        let needed = OptimizeSpace.bytesNeeded(largestFile: 10_000)
        let line = state.destinationSpace
        XCTAssertEqual(line?.value, "About \(OptimizeSpace.about(needed)) on “Archive”")
        XCTAssertEqual(
            line?.caption,
            "Room for every original that moves there. \(OptimizeSpace.about(free)) free."
        )
        XCTAssertEqual(line?.isRed, false)
        XCTAssertEqual(line?.neededBytes, needed)
        XCTAssertEqual(line?.freeBytes, free)
        XCTAssertEqual(line?.shortfallBytes, 0)
        XCTAssertFalse(state.blocked)
        XCTAssertNil(state.blockedNote)
        XCTAssertEqual(state.sourceDrives, [source])
    }

    func testDestinationThatIsAlsoASourceAbsorbsMovedOriginals() {
        let media = AnotherFolderCheckedFile(url: URL(fileURLWithPath: "/Volumes/Media/MOVIES/a.mkv"), size: 2_000)
        let archive = AnotherFolderCheckedFile(url: URL(fileURLWithPath: "/Volumes/Archive/MOVIES/b.mkv"), size: 9_000)
        let mediaDrive = AnotherFolderSourceDrive(
            volumeID: "media",
            name: "Media",
            neededBytes: 40,
            freeBytes: 8_000_000_000,
            freeKnown: true
        )
        let archiveBase: Int64 = 70
        let archiveDrive = AnotherFolderSourceDrive(
            volumeID: "archive",
            name: "Archive",
            neededBytes: archiveBase,
            freeBytes: 8_000_000_000,
            freeKnown: true
        )
        let state = ready(
            files: [media, archive],
            root: destinationRoot,
            free: 8_000_000_000,
            source: [mediaDrive, archiveDrive]
        )
        let added = OptimizeSpace.bytesNeeded(largestFile: 2_000)
        XCTAssertNil(state.destinationSpace)
        XCTAssertNil(state.blockedNote)
        XCTAssertFalse(state.blocked)
        XCTAssertEqual(state.sourceDrives[0], mediaDrive)
        XCTAssertEqual(state.sourceDrives[1].neededBytes, archiveBase + added)
    }

    func testSameDriveNeedsNoExtraRoom() {
        let files = [
            AnotherFolderCheckedFile(url: URL(fileURLWithPath: "/Volumes/Archive/MOVIES/a.mkv"), size: 2_000),
            AnotherFolderCheckedFile(url: URL(fileURLWithPath: "/Volumes/Archive/MOVIES/b.mkv"), size: 4_000)
        ]
        let source = AnotherFolderSourceDrive(
            volumeID: "archive",
            name: "Archive",
            neededBytes: 55,
            freeBytes: 8_000_000_000,
            freeKnown: true
        )
        let state = ready(files: files, root: destinationRoot, free: 8_000_000_000, source: [source])
        XCTAssertNil(state.destinationSpace)
        XCTAssertFalse(state.blocked)
        XCTAssertEqual(state.sourceDrives, [source])
    }

    func testDestinationShortfallUsesTheRedCopy() {
        let file = AnotherFolderCheckedFile(url: URL(fileURLWithPath: "/Volumes/Media/MOVIES/a.mkv"), size: 20_000)
        let free: Int64 = 1_000
        let state = ready(files: [file], root: destinationRoot, free: free, source: [])
        let needed = OptimizeSpace.bytesNeeded(largestFile: 20_000)
        let shortfall = needed - free
        let line = state.destinationSpace
        XCTAssertEqual(line?.value, "Not enough space")
        XCTAssertEqual(
            line?.caption,
            "About \(OptimizeSpace.about(needed)) needed on “Archive”. \(OptimizeSpace.about(free)) free."
        )
        XCTAssertEqual(line?.isRed, true)
        XCTAssertEqual(line?.shortfallBytes, shortfall)
        XCTAssertEqual(
            state.blockedNote,
            "**Free up about \(OptimizeSpace.about(shortfall)) on “Archive”, or check fewer or smaller files.**"
        )
        XCTAssertTrue(state.blocked)
        XCTAssertFalse(state.originals.isRed)
        XCTAssertEqual(state.originals.value, "Moved to “Plex Archive” on “Archive”")
        XCTAssertEqual(state.originals.captionLine2, "Subfolders are kept. Set in Preferences.")
    }

    func testUnknownDestinationFreeSpaceDoesNotBlock() {
        let file = AnotherFolderCheckedFile(url: URL(fileURLWithPath: "/Volumes/Media/MOVIES/a.mkv"), size: 20_000)
        let state = ready(files: [file], root: destinationRoot, free: nil, source: [])
        XCTAssertEqual(state.destinationSpace?.isRed, false)
        XCTAssertEqual(
            state.destinationSpace?.caption,
            "Room for every original that moves there. \(OptimizeSheetContent.freeSpaceUnknown)."
        )
        XCTAssertFalse(state.blocked)
        XCTAssertNil(state.blockedNote)
    }

    func testSheetCarriesOption4AndLeavesTheOtherModesAlone() {
        let media = scannedFile("/Volumes/Media/MOVIES/a.mkv", size: 2_000)
        let archive = scannedFile("/Volumes/Archive/MOVIES/b.mkv", size: 3_000)
        let base = OptimizeSpace.bytesNeeded(largestFile: 3_000)
        let added = OptimizeSpace.bytesNeeded(largestFile: 2_000)
        let sheet = OptimizeSheetBuilder.content(
            files: [media, archive],
            originals: .chosenFolder,
            chosenFolder: URL(fileURLWithPath: "/Volumes/Archive/Plex Archive"),
            scannedRoot: URL(fileURLWithPath: "/Volumes/Media/MOVIES"),
            anotherFolderStatus: .ready(destinationRoot: destinationRoot),
            destination: snapshot(free: 9_000_000_000_000),
            volumeID: anotherFolderVolumeID,
            drive: { url in
                if url.path.hasPrefix("/Volumes/Archive") {
                    return DriveSnapshot(key: "archive", name: "Archive", hasTrash: true, freeBytes: base)
                }
                return DriveSnapshot(key: "media", name: "Media", hasTrash: true, freeBytes: 9_000_000_000_000)
            }
        )
        XCTAssertEqual(sheet.confirmTitle, "Optimize 2 Files")
        XCTAssertFalse(sheet.showPlexFootnote)
        XCTAssertFalse(sheet.showTrashWarning)
        XCTAssertFalse(sheet.isReplace)
        XCTAssertNil(sheet.anotherFolder?.destinationSpace)
        XCTAssertEqual(sheet.anotherFolder?.originals.isRed, false)
        XCTAssertEqual(sheet.drives.map(\.name), ["Media", "Archive"])
        XCTAssertEqual(sheet.drives[0].neededBytes, OptimizeSpace.bytesNeeded(largestFile: 2_000))
        XCTAssertTrue(sheet.drives[0].enough)
        XCTAssertEqual(sheet.drives[1].neededBytes, base + added)
        XCTAssertFalse(sheet.drives[1].enough)
        XCTAssertEqual(sheet.drives[1].shortfallBytes, added)
        XCTAssertTrue(sheet.blocked)
        XCTAssertEqual(sheet.anotherFolder?.blocked, true)
        XCTAssertEqual(
            sheet.spaceError,
            "Free up about \(OptimizeSpace.about(added)) on “Archive”, or check fewer or smaller files."
        )
        XCTAssertEqual(sheet.drives[0].originalsTitle, "Moved to “Plex Archive” on “Archive”")

        let folder = OptimizeSheetBuilder.content(files: [media], originals: .folder) { _ in
            DriveSnapshot(key: "media", name: "Media", hasTrash: true, freeBytes: 9_000_000_000_000)
        }
        XCTAssertNil(folder.anotherFolder)
        XCTAssertTrue(folder.showPlexFootnote)
        XCTAssertFalse(folder.blocked)
        XCTAssertEqual(folder.drives.first?.originalsTitle, OptimizeSheetContent.originalsTitle)
        XCTAssertEqual(folder.confirmTitle, "Optimize 1 File")
    }

    func testSuccessDetailNamesTheDestinationRootAndKeepsTheOldStrings() {
        let root = "/Volumes/Archive/Plex Archive/MOVIES"
        XCTAssertEqual(
            OptimizeOutcomeCopy.successDetail(
                movedToTrash: false,
                usedOriginals: true,
                anotherFolderRoot: root
            ),
            "Originals are in \(root), with the same subfolders."
        )
        XCTAssertEqual(
            OptimizeOutcomeCopy.successDetail(movedToTrash: false, usedOriginals: true, replaced: true, anotherFolderRoot: root),
            "Originals are in \(root), with the same subfolders."
        )
        XCTAssertEqual(
            OptimizeOutcomeCopy.successDetail(movedToTrash: false, usedOriginals: false),
            "Originals are in an Originals folder next to each file."
        )
        XCTAssertEqual(
            OptimizeOutcomeCopy.successDetail(movedToTrash: false, usedOriginals: true),
            "Originals are in an Originals folder next to each file."
        )
        XCTAssertEqual(
            OptimizeOutcomeCopy.successDetail(movedToTrash: true, usedOriginals: false),
            "Originals were moved to the Trash."
        )
        XCTAssertEqual(
            OptimizeOutcomeCopy.successDetail(movedToTrash: true, usedOriginals: true),
            "Originals were moved to the Trash, except on drives with no Trash, where they're in Originals folders."
        )
        XCTAssertEqual(
            OptimizeOutcomeCopy.successDetail(movedToTrash: false, usedOriginals: false, replaced: true),
            "Optimized files replaced the originals. No backup was kept."
        )
    }

    private var destinationRoot: URL {
        URL(fileURLWithPath: "/Volumes/Archive/Plex Archive/MOVIES")
    }

    private func snapshot(free: Int64?) -> AnotherFolderDestinationSnapshot {
        AnotherFolderDestinationSnapshot(
            displayName: "Plex Archive",
            driveDisplayName: "Archive",
            freeBytes: free
        )
    }

    private func ready(
        files: [AnotherFolderCheckedFile],
        root: URL,
        free: Int64?,
        source: [AnotherFolderSourceDrive] = []
    ) -> AnotherFolderSheetState {
        AnotherFolderSheet.state(
            files: files,
            status: .ready(destinationRoot: root),
            chosenFolder: URL(fileURLWithPath: "/Volumes/Archive/Plex Archive"),
            scannedRoot: URL(fileURLWithPath: "/Volumes/Media/MOVIES"),
            destination: snapshot(free: free),
            sourceDrives: source,
            volumeID: anotherFolderVolumeID
        )
    }

    private func sheet(
        status: AnotherFolderStatus,
        chosen: URL?,
        scanned: URL?,
        destination: AnotherFolderDestinationSnapshot?,
        files: [AnotherFolderCheckedFile],
        source: [AnotherFolderSourceDrive]
    ) -> AnotherFolderSheetState {
        AnotherFolderSheet.state(
            files: files,
            status: status,
            chosenFolder: chosen,
            scannedRoot: scanned,
            destination: destination,
            sourceDrives: source,
            volumeID: anotherFolderVolumeID
        )
    }

    private func scannedFile(_ path: String, size: Int64) -> ScannedFile {
        ScannedFile(
            url: URL(fileURLWithPath: path),
            name: URL(fileURLWithPath: path).lastPathComponent,
            relativeFolder: "MOVIES",
            size: size,
            status: .end
        )
    }
}

@Sendable
private func anotherFolderVolumeID(_ url: URL) -> String? {
    if url.path.hasPrefix("/Volumes/Archive") { return "archive" }
    if url.path.hasPrefix("/Volumes/Media") { return "media" }
    return "other"
}
