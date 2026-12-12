import Foundation
import XCTest
@testable import CueFluxCore

final class AnotherFolderSheetTests: XCTestCase {
    private let destinationURL = URL(fileURLWithPath: "/Volumes/A/Plex Archive/MOVIES (2)")
    private let chosenFolderURL = URL(fileURLWithPath: "/Volumes/A/Plex Archive")

    private let nameUsedNote = "\u{201C}MOVIES\u{201D} is already used in \u{201C}Plex Archive\u{201D} by another folder. These originals go to \u{201C}MOVIES (2)\u{201D} instead, kept separate."

    private var takenPlan: ChosenFolderDestinationPlan {
        ChosenFolderDestinationPlan(
            baseName: "MOVIES",
            resolvedName: "MOVIES (2)",
            destinationRoot: destinationURL,
            baseTakenByAnotherFolder: true
        )
    }

    private var clearPlan: ChosenFolderDestinationPlan {
        ChosenFolderDestinationPlan(
            baseName: "MOVIES",
            resolvedName: "MOVIES (2)",
            destinationRoot: destinationURL
        )
    }

    private var sampleFile: ScannedFile {
        ScannedFile(
            url: URL(fileURLWithPath: "/a/b.mkv"),
            name: "b.mkv",
            relativeFolder: "",
            size: 100,
            status: .end
        )
    }

    private var sourceDrive: (URL) -> DriveSnapshot {
        { _ in
            DriveSnapshot(key: "k", name: "Src", hasTrash: true, freeBytes: 1_000_000)
        }
    }

    private func makeInfo(
        status: ChosenFolderStatus,
        plan: ChosenFolderDestinationPlan?,
        destinationSpace: AnotherFolderSpace? = nil
    ) -> AnotherFolderSheetInfo {
        AnotherFolderSheetInfo.make(
            status: status,
            chosenFolder: chosenFolderURL,
            chosenFolderName: "Plex Archive",
            chosenDriveName: "A",
            plan: plan,
            destinationSpace: destinationSpace
        )
    }

    func testNameUsedNoteMatchesTheTakenFolderCopy() {
        let note = AnotherFolderSheetInfo.nameUsedNote(
            baseName: "MOVIES",
            chosenFolderName: "Plex Archive",
            resolvedName: "MOVIES (2)"
        )
        XCTAssertEqual(note, nameUsedNote)
    }

    func testNoteIsPresentOnlyWhenReadyAndBaseIsTaken() {
        let readyTaken = makeInfo(
            status: .ready(destinationRoot: destinationURL),
            plan: takenPlan
        )
        XCTAssertEqual(readyTaken.nameUsedNote, nameUsedNote)

        let readyClear = makeInfo(
            status: .ready(destinationRoot: destinationURL),
            plan: clearPlan
        )
        XCTAssertNil(readyClear.nameUsedNote)

        let noFolder = makeInfo(status: .noFolder, plan: takenPlan)
        XCTAssertNil(noFolder.nameUsedNote)
    }

    func testDestinationPathIsSetOnlyWhenReady() {
        let ready = makeInfo(
            status: .ready(destinationRoot: destinationURL),
            plan: takenPlan
        )
        XCTAssertEqual(ready.destinationPath, destinationURL.path)

        let noFolder = makeInfo(status: .noFolder, plan: takenPlan)
        XCTAssertNil(noFolder.destinationPath)
    }

    func testDestinationSpaceSkipsSourceDrivesAndReportsRoom() {
        let source = DriveSnapshot(key: "src", name: "Source", hasTrash: true, freeBytes: 9_000)
        let onSource = AnotherFolderSheetInfo.destinationSpace(
            neededBytes: 100,
            destination: source,
            sourceDriveKeys: Set(["src"])
        )
        XCTAssertNil(onSource)

        let roomy = DriveSnapshot(key: "dest", name: "Dest", hasTrash: true, freeBytes: 1_000_000)
        let withRoom = AnotherFolderSheetInfo.destinationSpace(
            neededBytes: 100,
            destination: roomy,
            sourceDriveKeys: Set(["src"])
        )
        XCTAssertEqual(withRoom?.enough, true)

        let needed: Int64 = 1_000
        let free: Int64 = 250
        let tight = DriveSnapshot(key: "dest", name: "Dest", hasTrash: false, freeBytes: free)
        let withoutRoom = AnotherFolderSheetInfo.destinationSpace(
            neededBytes: needed,
            destination: tight,
            sourceDriveKeys: Set(["src"])
        )
        XCTAssertEqual(withoutRoom?.enough, false)
        XCTAssertEqual(withoutRoom?.shortfallBytes, needed - free)
    }

    func testBuilderBlocksChosenFolderUntilReadyAndKeepsPlainBlockWhenThereIsRoom() {
        let blockedSheet = OptimizeSheetBuilder.content(
            files: [sampleFile],
            originals: .chosenFolder,
            drive: sourceDrive,
            anotherFolder: makeInfo(status: .noFolder, plan: nil)
        )
        XCTAssertTrue(blockedSheet.blocked)
        XCTAssertNotNil(blockedSheet.anotherFolder)

        let destination = DriveSnapshot(key: "dest", name: "Dest", hasTrash: true, freeBytes: 1_000_000)
        let space = AnotherFolderSheetInfo.destinationSpace(
            neededBytes: 100,
            destination: destination,
            sourceDriveKeys: Set(["k"])
        )
        XCTAssertEqual(space?.enough, true)
        let readySheet = OptimizeSheetBuilder.content(
            files: [sampleFile],
            originals: .chosenFolder,
            drive: sourceDrive,
            anotherFolder: makeInfo(
                status: .ready(destinationRoot: destinationURL),
                plan: takenPlan,
                destinationSpace: space
            )
        )
        let plain = OptimizeSheetBuilder.content(
            files: [sampleFile],
            originals: .chosenFolder,
            drive: sourceDrive
        )
        XCTAssertEqual(readySheet.blocked, plain.blocked)

        let folderSheet = OptimizeSheetBuilder.content(
            files: [sampleFile],
            originals: .folder,
            drive: sourceDrive,
            anotherFolder: makeInfo(
                status: .ready(destinationRoot: destinationURL),
                plan: takenPlan
            )
        )
        XCTAssertNil(folderSheet.anotherFolder)
    }

    func testIsReadyMatchesOnlyTheReadyCase() {
        XCTAssertFalse(ChosenFolderStatus.noFolder.isReady)
        XCTAssertTrue(ChosenFolderStatus.ready(destinationRoot: destinationURL).isReady)
    }
}
