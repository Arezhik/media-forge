import XCTest
@testable import CueFluxCore

final class AnotherFolderAssemblerTests: XCTestCase {
    private var root: URL?

    override func setUpWithError() throws {
        try super.setUpWithError()
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("cueflux-another-folder-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        root = directory
    }

    override func tearDownWithError() throws {
        if let root {
            try? FileManager.default.removeItem(at: root)
        }
        root = nil
        try super.tearDownWithError()
    }

    func testNilChosenFolderIsNoFolderWithNilNote() throws {
        let scanned = try makeDirectory("MOVIES")
        let info = assemble(chosenFolder: nil, scanned: scanned, files: [])
        XCTAssertEqual(info.status, .noFolder)
        XCTAssertNil(info.nameUsedNote)
    }

    func testMissingChosenFolderIsUnavailable() throws {
        let scanned = try makeDirectory("MOVIES")
        let chosen = try XCTUnwrap(root).appendingPathComponent("Missing", isDirectory: true)
        let info = assemble(chosenFolder: chosen, scanned: scanned, files: [])
        guard case .unavailable = info.status else {
            XCTFail("expected unavailable, got \(info.status)")
            return
        }
    }

    func testChosenEqualToScannedIsScanned() throws {
        let scanned = try makeDirectory("MOVIES")
        let info = assemble(chosenFolder: scanned, scanned: scanned, files: [])
        XCTAssertEqual(info.status, .isScanned)
    }

    func testReadyNothingTakenUsesScannedFolderNameWithoutNote() throws {
        let scanned = try makeDirectory("MOVIES")
        let chosen = try makeDirectory("Chosen")
        let info = assemble(chosenFolder: chosen, scanned: scanned, files: [])
        XCTAssertTrue(info.status.isReady)
        XCTAssertTrue(info.destinationPath?.hasSuffix(scanned.lastPathComponent) == true)
        XCTAssertNil(info.nameUsedNote)
    }

    func testMarkedBaseFolderNotesTheResolvedName() throws {
        let scanned = try makeDirectory("MOVIES")
        let chosen = try makeDirectory("Chosen")
        let base = chosen.appendingPathComponent("MOVIES", isDirectory: true)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        let marker = base.appendingPathComponent(ChosenFolderOwnerMarker.fileName)
        try Data("/other/MOVIES".utf8).write(to: marker)
        let info = assemble(chosenFolder: chosen, scanned: scanned, files: [])
        XCTAssertEqual(
            info.nameUsedNote,
            AnotherFolderSheetInfo.nameUsedNote(
                baseName: "MOVIES",
                chosenFolderName: "Chosen",
                resolvedName: "MOVIES (2)"
            )
        )
    }

    func testUnmarkedBaseFolderKeepsNameWithoutNote() throws {
        let scanned = try makeDirectory("MOVIES")
        let chosen = try makeDirectory("Chosen")
        let base = chosen.appendingPathComponent("MOVIES", isDirectory: true)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        let info = assemble(chosenFolder: chosen, scanned: scanned, files: [])
        XCTAssertNil(info.nameUsedNote)
        XCTAssertTrue(info.destinationPath?.hasSuffix("MOVIES") == true)
    }

    func testSameVolumeOmitsDestinationSpace() throws {
        let scanned = try makeDirectory("MOVIES")
        let chosen = try makeDirectory("Chosen")
        let info = assemble(chosenFolder: chosen, scanned: scanned, files: [sampleFile(scanned: scanned)])
        XCTAssertNil(info.destinationSpace)
    }

    func testDifferentVolumeReportsEnoughSpace() throws {
        let scanned = try makeDirectory("MOVIES")
        let chosen = try makeDirectory("Chosen")
        let info = AnotherFolderAssembler.info(
            chosenFolder: chosen,
            scanned: scanned,
            files: [sampleFile(scanned: scanned)],
            caseSensitive: true,
            exists: directoryExists,
            isWritable: { _ in true },
            displayName: { $0.lastPathComponent },
            snapshot: { url in
                DriveSnapshot(
                    key: url.path.hasPrefix(chosen.path) ? "dest" : "src",
                    name: "Disk",
                    hasTrash: false,
                    freeBytes: 10_000_000_000
                )
            },
            volumeID: { $0.path.hasPrefix(chosen.path) ? "d" : "s" }
        )
        let space = try XCTUnwrap(info.destinationSpace)
        XCTAssertTrue(space.enough)
    }

    private func sampleFile(scanned: URL) -> ScannedFile {
        ScannedFile(
            url: scanned.appendingPathComponent("a.mkv"),
            name: "a.mkv",
            relativeFolder: "",
            size: 100,
            status: .end
        )
    }

    private func assemble(chosenFolder: URL?, scanned: URL?, files: [ScannedFile]) -> AnotherFolderSheetInfo {
        AnotherFolderAssembler.info(
            chosenFolder: chosenFolder,
            scanned: scanned,
            files: files,
            caseSensitive: true,
            exists: directoryExists,
            isWritable: { _ in true },
            displayName: { $0.lastPathComponent },
            snapshot: { _ in
                DriveSnapshot(key: "dest", name: "Disk", hasTrash: false, freeBytes: 10_000_000_000)
            },
            volumeID: { _ in "v" }
        )
    }

    private func directoryExists(_ url: URL) -> Bool {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) && isDirectory.boolValue
    }

    private func makeDirectory(_ name: String) throws -> URL {
        let url = try XCTUnwrap(root).appendingPathComponent(name, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
}
