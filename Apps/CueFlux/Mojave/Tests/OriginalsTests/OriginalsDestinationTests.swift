import XCTest
@testable import CueFluxMojaveCore

final class OriginalsDestinationTests: XCTestCase {
    func testUnknownSavedModeBecomesFolderEvenWhenTrashFlagIsOn() {
        XCTAssertEqual(OriginalsMode.migrated(newRaw: "nope", oldTrashFlag: true), .folder)
        XCTAssertEqual(OriginalsMode.migrated(newRaw: "", oldTrashFlag: true), .folder)
        XCTAssertEqual(OriginalsMode.migrated(newRaw: nil, oldTrashFlag: true), .trash)
        XCTAssertEqual(OriginalsMode.migrated(newRaw: nil, oldTrashFlag: false), .folder)
        XCTAssertEqual(OriginalsMode.migrated(newRaw: nil, oldTrashFlag: nil), .folder)
    }

    func testEachRawValueRoundTripsIncludingChosenFolder() {
        XCTAssertEqual(OriginalsMode.folder.rawValue, "folder")
        XCTAssertEqual(OriginalsMode.trash.rawValue, "trash")
        XCTAssertEqual(OriginalsMode.replace.rawValue, "replace")
        XCTAssertEqual(OriginalsMode.chosenFolder.rawValue, "chosenFolder")
        for mode in OriginalsMode.allCases {
            XCTAssertEqual(OriginalsMode(rawValue: mode.rawValue), mode)
            XCTAssertEqual(OriginalsMode.migrated(newRaw: mode.rawValue, oldTrashFlag: true), mode)
        }
        XCTAssertEqual(OriginalsMode.chosenFolder.summaryText, "Another folder")
        XCTAssertEqual(OriginalsMode.folder.summaryText, "Originals folder")
        XCTAssertEqual(OriginalsMode.trash.summaryText, "Trash")
        XCTAssertEqual(OriginalsMode.replace.summaryText, "Replace in place")
    }

    func testChosenFolderSheetWithoutAFolderIsBlocked() {
        let chosen = sheet(originals: .chosenFolder)
        XCTAssertEqual(chosen.drives.first?.originalsTitle, "No folder chosen")
        XCTAssertEqual(
            chosen.drives.first?.originalsCaption,
            "Originals need a destination. Set in Preferences."
        )
        XCTAssertEqual(chosen.confirmTitle, "Optimize 1 File")
        XCTAssertFalse(chosen.showPlexFootnote)
        XCTAssertTrue(chosen.blocked)
        XCTAssertEqual(chosen.anotherFolder?.originals.linkTitle, AnotherFolderSheet.chooseLink)
        XCTAssertEqual(chosen.anotherFolder?.originals.isRed, true)
        let folder = sheet(originals: .folder)
        XCTAssertNil(folder.anotherFolder)
        XCTAssertTrue(folder.showPlexFootnote)
        XCTAssertEqual(folder.drives.first?.originalsTitle, OptimizeSheetContent.originalsTitle)
        XCTAssertEqual(sheet(originals: .trash).drives.first?.originalsTitle, OptimizeSheetContent.trashTitle)
        XCTAssertEqual(sheet(originals: .replace).drives.first?.originalsTitle, OptimizeSheetContent.replaceTitle)
        XCTAssertNil(sheet(originals: .replace).anotherFolder)
    }

    func testIntendedStrategyNamesAnotherFolder() {
        XCTAssertEqual(
            OptimizeRunner.intendedStrategy(originals: .chosenFolder, hasTrash: true),
            ReplaceKind.anotherFolder.rawValue
        )
        XCTAssertEqual(ReplaceKind.anotherFolder.rawValue, "Another folder")
    }

    func testDestinationKeepsScannedNameAndSubfolders() {
        let scanned = URL(fileURLWithPath: "/tmp/x/Cheers")
        let chosen = URL(fileURLWithPath: "/tmp/y/Plex Archive")
        let target = AnotherFolderTarget(scannedRoot: scanned, chosenFolder: chosen, caseSensitive: true)
        let file = URL(fileURLWithPath: "/tmp/x/Cheers/Season 01/Pilot Episode.mkv")
        let dest = target.destination(for: file)
        XCTAssertEqual(
            standardizedPath(dest),
            "/tmp/y/Plex Archive/Cheers/Season 01/Pilot Episode.mkv"
        )
    }

    func testRootLevelFileLandsInDestinationRoot() {
        let scanned = URL(fileURLWithPath: "/tmp/x/Cheers")
        let chosen = URL(fileURLWithPath: "/tmp/y/Plex Archive")
        let target = AnotherFolderTarget(scannedRoot: scanned, chosenFolder: chosen, caseSensitive: true)
        let file = URL(fileURLWithPath: "/tmp/x/Cheers/a.mkv")
        let dest = target.destination(for: file)
        let root = target.destinationRoot(volumeName: "unused")
        XCTAssertEqual(standardizedPath(dest?.deletingLastPathComponent()), standardizedPath(root))
        XCTAssertEqual(dest?.lastPathComponent, "a.mkv")
    }

    func testFileOutsideScannedRootHasNoDestination() {
        let target = AnotherFolderTarget(
            scannedRoot: URL(fileURLWithPath: "/tmp/x/Cheers"),
            chosenFolder: URL(fileURLWithPath: "/tmp/y/Plex Archive"),
            caseSensitive: true
        )
        XCTAssertNil(target.destination(for: URL(fileURLWithPath: "/tmp/x/Other/a.mkv")))
        XCTAssertNil(target.destination(for: URL(fileURLWithPath: "/tmp/x/Cheers2/a.mkv")))
    }

    func testSymlinkedScannedRootMapsTheRealFile() throws {
        let root = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let real = root.appendingPathComponent("real-cheers", isDirectory: true)
        let season = real.appendingPathComponent("Season 01", isDirectory: true)
        try FileManager.default.createDirectory(at: season, withIntermediateDirectories: true)
        let file = season.appendingPathComponent("a.mkv")
        try Data("mkv".utf8).write(to: file)
        let link = root.appendingPathComponent("Cheers")
        try FileManager.default.createSymbolicLink(atPath: link.path, withDestinationPath: real.path)
        let chosen = root.appendingPathComponent("Plex Archive", isDirectory: true)
        let target = AnotherFolderTarget(scannedRoot: link, chosenFolder: chosen, caseSensitive: true)
        let viaLink = link.appendingPathComponent("Season 01").appendingPathComponent("a.mkv")
        let expected = chosen
            .appendingPathComponent("Cheers")
            .appendingPathComponent("Season 01")
            .appendingPathComponent("a.mkv")
        XCTAssertEqual(standardizedPath(target.destination(for: viaLink)), standardizedPath(expected))
        XCTAssertEqual(standardizedPath(target.destination(for: file)), standardizedPath(expected))
        let outside = root.appendingPathComponent("other").appendingPathComponent("a.mkv")
        XCTAssertNil(target.destination(for: outside))
    }

    func testVolumeNameReplacesEmptyOrRootScannedName() {
        let chosen = URL(fileURLWithPath: "/tmp/y/Plex Archive")
        let root = AnotherFolderTarget(
            scannedRoot: URL(fileURLWithPath: "/"),
            chosenFolder: chosen,
            caseSensitive: true
        )
        XCTAssertEqual(
            standardizedPath(root.destinationRoot(volumeName: "Media")),
            "/tmp/y/Plex Archive/Media"
        )
        let file = root.destination(for: URL(fileURLWithPath: "/a.mkv"), volumeName: "Media")
        XCTAssertEqual(standardizedPath(file), "/tmp/y/Plex Archive/Media/a.mkv")
    }

    func testRefusalCasesAndAllowedFolders() {
        let movies = URL(fileURLWithPath: "/Volumes/Media/Movies")
        XCTAssertEqual(
            AnotherFolderRefusal.refusal(scanned: movies, chosen: movies.appendingPathComponent("Extras"), caseSensitive: false),
            .inside
        )
        XCTAssertEqual(
            AnotherFolderRefusal.refusal(scanned: movies, chosen: movies, caseSensitive: false),
            .isScanned
        )
        XCTAssertEqual(
            AnotherFolderRefusal.refusal(
                scanned: movies,
                chosen: URL(fileURLWithPath: "/Volumes/Media/Movies/"),
                caseSensitive: true
            ),
            .isScanned
        )
        XCTAssertEqual(
            AnotherFolderRefusal.refusal(
                scanned: movies,
                chosen: URL(fileURLWithPath: "/Volumes/Media"),
                caseSensitive: false
            ),
            .parentOfScanned
        )
        XCTAssertNil(
            AnotherFolderRefusal.refusal(
                scanned: URL(fileURLWithPath: "/Volumes/Media/Library/Movies"),
                chosen: URL(fileURLWithPath: "/Volumes/Media"),
                caseSensitive: false
            )
        )
        XCTAssertNil(
            AnotherFolderRefusal.refusal(
                scanned: movies,
                chosen: URL(fileURLWithPath: "/Volumes/Media/Archive"),
                caseSensitive: false
            )
        )
        let extras = URL(fileURLWithPath: "/Volumes/Media/Extras")
        XCTAssertNil(
            AnotherFolderRefusal.refusal(
                scanned: extras,
                chosen: URL(fileURLWithPath: "/Volumes/Media/Extras2"),
                caseSensitive: false
            )
        )
        XCTAssertEqual(
            AnotherFolderRefusal.refusal(
                scanned: extras,
                chosen: extras.appendingPathComponent("nested"),
                caseSensitive: true
            ),
            .inside
        )
    }

    func testRefusalCaseFoldingFollowsTheVolume() {
        let scanned = URL(fileURLWithPath: "/Volumes/Media/Cheers")
        let chosen = URL(fileURLWithPath: "/volumes/media/cheers")
        XCTAssertEqual(
            AnotherFolderRefusal.refusal(scanned: scanned, chosen: chosen, caseSensitive: false),
            .isScanned
        )
        XCTAssertNil(AnotherFolderRefusal.refusal(scanned: scanned, chosen: chosen, caseSensitive: true))

        let decomposed = "Cafe\u{0301}"
        let composed = "Caf\u{00e9}"
        XCTAssertEqual(
            AnotherFolderRefusal.refusal(
                scanned: URL(fileURLWithPath: "/tmp/\(decomposed)"),
                chosen: URL(fileURLWithPath: "/tmp/\(composed)"),
                caseSensitive: true
            ),
            .isScanned
        )
    }

    func testStatusOrderSkipsRefusalsUntilTheFolderExists() {
        let scanned = URL(fileURLWithPath: "/tmp/library/Movies")
        let inside = scanned.appendingPathComponent("Originals")
        XCTAssertEqual(
            AnotherFolderStatus.status(
                chosen: nil,
                scanned: scanned,
                caseSensitive: false,
                exists: { _ in false },
                isWritable: { _ in false },
                displayName: { _ in "ignored" }
            ),
            .noFolder
        )
        XCTAssertEqual(
            AnotherFolderStatus.status(
                chosen: inside,
                scanned: scanned,
                caseSensitive: false,
                exists: { _ in false },
                isWritable: { _ in false },
                displayName: { $0.lastPathComponent }
            ),
            .unavailable(name: "Originals")
        )
        XCTAssertEqual(
            AnotherFolderStatus.status(
                chosen: inside,
                scanned: scanned,
                caseSensitive: false,
                exists: { _ in true },
                isWritable: { _ in false },
                displayName: { $0.lastPathComponent }
            ),
            .inside
        )
        XCTAssertEqual(
            AnotherFolderStatus.status(
                chosen: scanned,
                scanned: scanned,
                caseSensitive: true,
                exists: { _ in true },
                isWritable: { _ in false },
                displayName: { $0.lastPathComponent }
            ),
            .isScanned
        )
        XCTAssertEqual(
            AnotherFolderStatus.status(
                chosen: scanned.deletingLastPathComponent(),
                scanned: scanned,
                caseSensitive: true,
                exists: { _ in true },
                isWritable: { _ in false },
                displayName: { $0.lastPathComponent }
            ),
            .parentOfScanned
        )
        let sibling = URL(fileURLWithPath: "/tmp/library/Archive")
        XCTAssertEqual(
            AnotherFolderStatus.status(
                chosen: sibling,
                scanned: scanned,
                caseSensitive: true,
                exists: { _ in true },
                isWritable: { _ in false },
                displayName: { _ in "Archive" }
            ),
            .notWritable(name: "Archive")
        )
        let ready = AnotherFolderStatus.status(
            chosen: sibling,
            scanned: scanned,
            caseSensitive: true,
            exists: { _ in true },
            isWritable: { _ in true },
            displayName: { $0.lastPathComponent }
        )
        XCTAssertEqual(
            ready,
            .ready(destinationRoot: sibling.appendingPathComponent("Movies", isDirectory: true))
        )
    }

    func testStatusWithoutAScannedFolderSkipsRefusal() {
        let chosen = URL(fileURLWithPath: "/tmp/library/Movies/Originals")
        let status = AnotherFolderStatus.status(
            chosen: chosen,
            scanned: nil,
            caseSensitive: false,
            exists: { _ in true },
            isWritable: { _ in true },
            displayName: { $0.lastPathComponent }
        )
        XCTAssertEqual(status, .ready(destinationRoot: chosen))
    }

    func testMissingFolderIsUnavailableAndNothingIsCreated() throws {
        let root = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let chosen = root.appendingPathComponent("Plex Archive")
        let status = AnotherFolderStatus.status(
            chosen: chosen,
            scanned: root.appendingPathComponent("Cheers"),
            caseSensitive: true,
            exists: { FileManager.default.fileExists(atPath: $0.path) },
            isWritable: { _ in true },
            displayName: { $0.lastPathComponent }
        )
        XCTAssertEqual(status, .unavailable(name: "Plex Archive"))
        XCTAssertFalse(FileManager.default.fileExists(atPath: chosen.path))
    }

    func testDestinationBytesNeededChargesCrossVolumeOnce() {
        let chosen = URL(fileURLWithPath: "/Volumes/Archive/Plex Archive")
        let same = URL(fileURLWithPath: "/Volumes/Archive/Movies/a.mkv")
        let other = URL(fileURLWithPath: "/Volumes/Media/Movies/b.mkv")
        let unknown = URL(fileURLWithPath: "/Volumes/Media/Movies/c.mkv")
        let files: [(url: URL, size: Int64)] = [
            (same, 1_000),
            (other, 2_000),
            (unknown, 4_000)
        ]
        let none = AnotherFolderTarget.destinationBytesNeeded(files: files, chosen: chosen) { _ in "disk" }
        XCTAssertEqual(none, 0)
        let needed = AnotherFolderTarget.destinationBytesNeeded(files: files, chosen: chosen) { url in
            if url == unknown { return nil }
            if url.path.hasPrefix("/Volumes/Archive") { return "archive" }
            return "media"
        }
        XCTAssertEqual(needed, OptimizeSpace.bytesNeeded(largestFile: 6_000))
        let unknownChosen = AnotherFolderTarget.destinationBytesNeeded(
            files: [(same, 100)],
            chosen: chosen,
            volumeID: { _ in nil }
        )
        XCTAssertEqual(unknownChosen, OptimizeSpace.bytesNeeded(largestFile: 100))
    }

    func testChosenFolderRecordSavesPathAndBookmarkSeparately() {
        let suite = "CueFluxOriginals.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        XCTAssertNil(ChosenFolderRecord.load(from: defaults))
        XCTAssertEqual(ChosenFolderRecord.pathKey, "originalsChosenFolderPath")
        XCTAssertEqual(ChosenFolderRecord.bookmarkKey, "originalsChosenFolderBookmark")

        let bookmark = Data([1, 2, 3, 4])
        let stored = ChosenFolderRecord(path: "/Volumes/Archive/Plex Archive", bookmark: bookmark)
        stored.save(to: defaults)
        XCTAssertEqual(defaults.string(forKey: ChosenFolderRecord.pathKey), stored.path)
        XCTAssertEqual(defaults.data(forKey: ChosenFolderRecord.bookmarkKey), bookmark)
        XCTAssertEqual(ChosenFolderRecord.load(from: defaults), stored)

        let cleared = ChosenFolderRecord(path: stored.path, bookmark: nil)
        cleared.save(to: defaults)
        XCTAssertNil(defaults.object(forKey: ChosenFolderRecord.bookmarkKey))
        XCTAssertEqual(defaults.string(forKey: ChosenFolderRecord.pathKey), stored.path)
        XCTAssertEqual(ChosenFolderRecord.load(from: defaults), cleared)

        let data = try? JSONEncoder().encode(stored)
        let decoded = data.flatMap { try? JSONDecoder().decode(ChosenFolderRecord.self, from: $0) }
        XCTAssertEqual(decoded, stored)
    }

    func testChosenFolderReplaceDeletesTempAndKeepsTheOriginal() throws {
        let root = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let original = root.appendingPathComponent("show.mkv")
        let temp = root.appendingPathComponent("show.mkv.cueflux-temp")
        let originalData = Data("original-bytes".utf8)
        try originalData.write(to: original)
        try Data("temp-bytes".utf8).write(to: temp)

        XCTAssertThrowsError(
            try FileReplacer.replace(
                original: original,
                temp: temp,
                originals: .chosenFolder,
                hasTrash: true,
                trash: { url in
                    XCTFail("trash should not run")
                    return url
                },
                replaceItem: { _, _ in
                    XCTFail("replace should not run")
                }
            )
        ) { error in
            XCTAssertEqual(
                error as? ReplaceFailure,
                ReplaceFailure(reason: "No folder is chosen for originals.")
            )
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: temp.path))
        XCTAssertEqual(try Data(contentsOf: original), originalData)
    }

    private func sheet(originals: OriginalsMode, hasTrash: Bool = true) -> OptimizeSheetContent {
        let file = ScannedFile(
            url: URL(fileURLWithPath: "/tmp/x/Cheers/a.mkv"),
            name: "a.mkv",
            relativeFolder: "not-used",
            size: 100,
            status: .end
        )
        return OptimizeSheetBuilder.content(files: [file], originals: originals) { _ in
            DriveSnapshot(key: "disk", name: "Disk", hasTrash: hasTrash, freeBytes: 5_000_000_000)
        }
    }

    private func makeTempDirectory() throws -> URL {
        let root = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent("cueflux-originals-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }

    private func standardizedPath(_ url: URL?) -> String? {
        url?.standardizedFileURL.path
    }
}
