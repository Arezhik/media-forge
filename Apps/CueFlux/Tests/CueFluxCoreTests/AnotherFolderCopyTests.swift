import XCTest
@testable import CueFluxCore

final class AnotherFolderCopyTests: XCTestCase {
    func testSettingsNote() {
        XCTAssertNil(
            AnotherFolderCopy.settingsNote(
                status: .ready(destinationRoot: URL(fileURLWithPath: "/x")),
                scannedName: "MOVIES"
            )
        )
        XCTAssertEqual(
            AnotherFolderCopy.settingsNote(status: .noFolder, scannedName: "MOVIES"),
            "No folder chosen. Choose one before optimizing."
        )
        XCTAssertEqual(
            AnotherFolderCopy.settingsNote(status: .unavailable(name: "Plex Archive"), scannedName: "MOVIES"),
            "“Plex Archive” isn’t available. Connect the drive or choose another folder."
        )
        XCTAssertEqual(
            AnotherFolderCopy.settingsNote(status: .inside, scannedName: "MOVIES"),
            "This folder is inside “MOVIES”, the scanned folder. Choose a folder outside it."
        )
    }

    func testBlockedReadyIsNil() {
        XCTAssertNil(
            AnotherFolderCopy.blocked(
                status: .ready(destinationRoot: URL(fileURLWithPath: "/x")),
                chosenFolderName: "A",
                scannedName: "B"
            )
        )
    }

    func testBlockedNonReadyNotes() {
        let statuses: [ChosenFolderStatus] = [
            .noFolder,
            .unavailable(name: "Plex Archive"),
            .inside,
            .isScanned,
            .parentOfScanned,
            .notWritable(name: "Plex Archive"),
        ]
        for status in statuses {
            let copy = AnotherFolderCopy.blocked(
                status: status,
                chosenFolderName: "Extras",
                scannedName: "MOVIES"
            )
            XCTAssertNotNil(copy, "\(status)")
            XCTAssertTrue(copy?.note.hasPrefix("**") == true, "\(status)")
            XCTAssertTrue(copy?.note.hasSuffix(" No files were changed.") == true, "\(status)")
        }
    }

    func testBlockedNoFolder() {
        let copy = AnotherFolderCopy.blocked(
            status: .noFolder,
            chosenFolderName: "A",
            scannedName: "B"
        )
        XCTAssertEqual(copy?.value, "No folder chosen")
        XCTAssertEqual(copy?.caption, "Originals need a destination.")
        XCTAssertEqual(copy?.actionTitle, "Choose…")
    }

    func testBlockedUnavailable() {
        let copy = AnotherFolderCopy.blocked(
            status: .unavailable(name: "Plex Archive"),
            chosenFolderName: "A",
            scannedName: "B"
        )
        XCTAssertEqual(copy?.value, "Folder not available")
        XCTAssertNil(copy?.caption)
        XCTAssertEqual(copy?.actionTitle, "Change…")
    }

    func testBlockedInside() {
        let copy = AnotherFolderCopy.blocked(
            status: .inside,
            chosenFolderName: "Extras",
            scannedName: "MOVIES"
        )
        XCTAssertTrue(copy?.note.hasPrefix("**“Extras” is inside the scanned folder.**") == true)
        XCTAssertTrue(copy?.note.contains("Choose a folder outside “MOVIES”.") == true)
    }

    func testRefusalAlert() {
        let parent = AnotherFolderCopy.refusalAlert(
            .parentOfScanned,
            chosenName: "PlexMedia",
            scannedName: "MOVIES"
        )
        XCTAssertEqual(parent.title, "Originals would land in the scanned folder")
        XCTAssertTrue(parent.message.contains("choosing “PlexMedia” would put them in “MOVIES” itself"))

        let scanned = AnotherFolderCopy.refusalAlert(
            .isScanned,
            chosenName: "MOVIES",
            scannedName: "MOVIES"
        )
        let inside = AnotherFolderCopy.refusalAlert(
            .inside,
            chosenName: "Extras",
            scannedName: "MOVIES"
        )
        XCTAssertEqual(scanned.title, "Originals can’t go inside the scanned folder")
        XCTAssertEqual(inside.title, "Originals can’t go inside the scanned folder")
    }

    func testRowValue() {
        XCTAssertEqual(
            AnotherFolderCopy.rowValue(chosenFolderName: "Plex Archive", chosenDriveName: "Archive"),
            "Moved to “Plex Archive” on “Archive”"
        )
    }

    func testSpaceEnough() {
        let copy = AnotherFolderCopy.space(
            AnotherFolderSpace(name: "Archive", neededBytes: 100, freeBytes: 1000, enough: true, shortfallBytes: 0),
            aboutNeeded: "59.9 GB",
            free: "1.8 TB",
            shortfall: "0 KB"
        )
        XCTAssertEqual(copy.title, "About 59.9 GB on “Archive”")
        XCTAssertEqual(copy.caption, "Room for every original that moves there. 1.8 TB free.")
        XCTAssertNil(copy.redNote)
    }

    func testSpaceShort() {
        let copy = AnotherFolderCopy.space(
            AnotherFolderSpace(name: "Archive", neededBytes: 100, freeBytes: 10, enough: false, shortfallBytes: 90),
            aboutNeeded: "59.9 GB",
            free: "41.2 GB",
            shortfall: "18.7 GB"
        )
        XCTAssertEqual(copy.title, "Not enough space")
        XCTAssertEqual(copy.caption, "About 59.9 GB needed on “Archive”. 41.2 GB free.")
        XCTAssertEqual(
            copy.redNote,
            "Free up about 18.7 GB on “Archive”, or check fewer or smaller files."
        )
    }
}
