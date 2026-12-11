import Foundation
import XCTest
@testable import CueFluxCore

final class ChosenFolderDestinationTests: XCTestCase {
    private var scratch: URL!

    override func setUpWithError() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("chosen-folder-destination-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        scratch = url
    }

    override func tearDownWithError() throws {
        if let scratch {
            try? FileManager.default.removeItem(at: scratch)
        }
        scratch = nil
    }

    func testMigrationRules() {
        XCTAssertEqual(OriginalsMode.migrated(newRaw: "not-a-mode", oldTrashFlag: true), .folder)
        XCTAssertEqual(OriginalsMode.migrated(newRaw: "not-a-mode", oldTrashFlag: false), .folder)
        XCTAssertEqual(OriginalsMode.migrated(newRaw: "", oldTrashFlag: true), .folder)
        XCTAssertEqual(OriginalsMode.migrated(newRaw: nil, oldTrashFlag: true), .trash)
        XCTAssertEqual(OriginalsMode.migrated(newRaw: nil, oldTrashFlag: false), .folder)

        for mode in OriginalsMode.allCases {
            XCTAssertEqual(OriginalsMode.migrated(newRaw: mode.rawValue, oldTrashFlag: true), mode)
            XCTAssertEqual(OriginalsMode.migrated(newRaw: mode.rawValue, oldTrashFlag: false), mode)
        }
        XCTAssertEqual(OriginalsMode.migrated(newRaw: "chosenFolder", oldTrashFlag: false), .chosenFolder)
        XCTAssertEqual(OriginalsMode.migrated(newRaw: "chosenFolder", oldTrashFlag: true), .chosenFolder)
        XCTAssertEqual(OriginalsMode.chosenFolder.rawValue, "chosenFolder")
    }

    func testUserSelectableExcludesChosenFolder() {
        XCTAssertEqual(OriginalsMode.userSelectable, [.folder, .trash, .replace])
        XCTAssertFalse(OriginalsMode.userSelectable.contains(.chosenFolder))
        XCTAssertEqual(Array(OriginalsMode.allCases), [.folder, .trash, .replace, .chosenFolder])
    }

    func testChosenFolderSummaryText() {
        XCTAssertEqual(OriginalsMode.chosenFolder.summaryText, "Another folder")
    }

    func testDestinationKeepsSubfoldersRootFileAndRejectsOutside() throws {
        let scanned = scratch.appendingPathComponent("Movies")
        let chosen = scratch.appendingPathComponent("Chosen")
        let target = ChosenFolderTarget(scannedRoot: scanned, chosenFolder: chosen, caseSensitive: false)

        let nested = scanned.appendingPathComponent("A/B/c.mkv")
        let rootFile = scanned.appendingPathComponent("c.mkv")
        let outside = scratch.appendingPathComponent("other.mkv")
        let extras2 = scratch.appendingPathComponent("Extras2/a.mkv")
        let extras = scratch.appendingPathComponent("Extras")
        let extrasTarget = ChosenFolderTarget(scannedRoot: extras, chosenFolder: chosen, caseSensitive: false)

        XCTAssertEqual(target.destinationRoot(volumeName: "IGNORED").standardizedFileURL.path, chosen.appendingPathComponent("Movies").standardizedFileURL.path)
        XCTAssertEqual(target.destination(for: nested)?.standardizedFileURL.path, chosen.appendingPathComponent("Movies/A/B/c.mkv").standardizedFileURL.path)
        XCTAssertEqual(target.destination(for: rootFile)?.standardizedFileURL.path, chosen.appendingPathComponent("Movies/c.mkv").standardizedFileURL.path)
        XCTAssertNil(target.destination(for: outside))
        XCTAssertNil(target.destination(for: scanned))
        XCTAssertNil(extrasTarget.destination(for: extras2))
        XCTAssertNil(extrasTarget.destination(for: scratch.appendingPathComponent("Extras2")))
    }

    func testSymlinkedScannedRootKeepsTheLinkName() throws {
        let real = scratch.appendingPathComponent("RealMovies")
        try FileManager.default.createDirectory(at: real.appendingPathComponent("Sub"), withIntermediateDirectories: true)
        let file = real.appendingPathComponent("Sub/a.mkv")
        try Data("x".utf8).write(to: file)
        let rootFile = real.appendingPathComponent("root.mkv")
        try Data("r".utf8).write(to: rootFile)
        let link = scratch.appendingPathComponent("AliasMovies")
        try FileManager.default.createSymbolicLink(atPath: link.path, withDestinationPath: real.path)
        let chosen = scratch.appendingPathComponent("Chosen")
        let target = ChosenFolderTarget(scannedRoot: link, chosenFolder: chosen, caseSensitive: true)

        XCTAssertEqual(target.destinationRoot(volumeName: "IGNORED").standardizedFileURL.path, chosen.appendingPathComponent("AliasMovies").standardizedFileURL.path)
        let destination = target.destination(for: file)
        XCTAssertEqual(destination?.standardizedFileURL.path, chosen.appendingPathComponent("AliasMovies/Sub/a.mkv").standardizedFileURL.path)
        XCTAssertFalse(destination?.path.contains("RealMovies") ?? true)
        let throughLink = link.appendingPathComponent("Sub/a.mkv")
        XCTAssertEqual(target.destination(for: throughLink)?.standardizedFileURL.path, chosen.appendingPathComponent("AliasMovies/Sub/a.mkv").standardizedFileURL.path)
        XCTAssertEqual(target.destination(for: rootFile)?.standardizedFileURL.path, chosen.appendingPathComponent("AliasMovies/root.mkv").standardizedFileURL.path)
    }

    func testRootOrEmptyScannedNameUsesVolumeName() {
        let chosen = scratch.appendingPathComponent("Chosen")
        let root = ChosenFolderTarget(scannedRoot: URL(fileURLWithPath: "/"), chosenFolder: chosen, caseSensitive: true)
        XCTAssertEqual(
            root.destinationRoot(volumeName: "Macintosh HD").standardizedFileURL.path,
            chosen.appendingPathComponent("Macintosh HD").standardizedFileURL.path
        )
        let file = URL(fileURLWithPath: "/clip.mkv")
        XCTAssertEqual(
            root.destination(for: file, volumeName: "Macintosh HD")?.standardizedFileURL.path,
            chosen.appendingPathComponent("Macintosh HD/clip.mkv").standardizedFileURL.path
        )

        let emptyName = URL(fileURLWithPath: "/").appendingPathComponent("")
        if emptyName.lastPathComponent.isEmpty || emptyName.lastPathComponent == "/" {
            let target = ChosenFolderTarget(scannedRoot: emptyName, chosenFolder: chosen, caseSensitive: true)
            XCTAssertEqual(target.destinationRoot(volumeName: "Disk").lastPathComponent, "Disk")
        }
    }

    func testDestinationCaseFoldingAndCanonicalMapping() {
        let chosen = scratch.appendingPathComponent("Chosen")
        let scanned = scratch.appendingPathComponent("Extras")
        let folded = scratch.appendingPathComponent("extras/Clip.mkv")
        let insensitive = ChosenFolderTarget(scannedRoot: scanned, chosenFolder: chosen, caseSensitive: false)
        let sensitive = ChosenFolderTarget(scannedRoot: scanned, chosenFolder: chosen, caseSensitive: true)

        XCTAssertEqual(
            insensitive.destination(for: folded)?.standardizedFileURL.path,
            chosen.appendingPathComponent("Extras/Clip.mkv").standardizedFileURL.path
        )
        XCTAssertNil(sensitive.destination(for: folded))

        let decomposed = scratch.appendingPathComponent("Cafe\u{0301}")
        let precomposedFile = scratch.appendingPathComponent("Caf\u{00e9}/a.mkv")
        let decomposedTarget = ChosenFolderTarget(scannedRoot: decomposed, chosenFolder: chosen, caseSensitive: true)
        XCTAssertEqual(
            decomposedTarget.destination(for: precomposedFile)?.standardizedFileURL.path,
            chosen.appendingPathComponent("Cafe\u{0301}/a.mkv").standardizedFileURL.path
        )

        let lowerFile = scratch.appendingPathComponent("caf\u{00e9}/a.mkv")
        let accented = scratch.appendingPathComponent("Caf\u{00e9}")
        let accentInsensitive = ChosenFolderTarget(scannedRoot: accented, chosenFolder: chosen, caseSensitive: false)
        let accentSensitive = ChosenFolderTarget(scannedRoot: accented, chosenFolder: chosen, caseSensitive: true)
        XCTAssertNotNil(accentInsensitive.destination(for: lowerFile))
        XCTAssertNil(accentSensitive.destination(for: lowerFile))
    }

    func testRefusals() {
        let scanned = URL(fileURLWithPath: "/library/a/b/Movies")
        assertRefusal(scanned, scanned, caseSensitive: true, equals: .isScanned)
        assertRefusal(scanned, URL(fileURLWithPath: "/library/a/b/Movies/Sub"), caseSensitive: true, equals: .inside)
        assertRefusal(scanned, URL(fileURLWithPath: "/library/a/b"), caseSensitive: true, equals: .parentOfScanned)
        assertRefusal(scanned, URL(fileURLWithPath: "/library/a"), caseSensitive: true, equals: nil)
        assertRefusal(scanned, URL(fileURLWithPath: "/library/a/b/Music"), caseSensitive: true, equals: nil)

        let extras = URL(fileURLWithPath: "/library/Extras")
        assertRefusal(extras, URL(fileURLWithPath: "/library/Extras2"), caseSensitive: true, equals: nil)
        assertRefusal(extras, URL(fileURLWithPath: "/library/Extras2/nope"), caseSensitive: false, equals: nil)
        assertRefusal(extras, URL(fileURLWithPath: "/library/extras"), caseSensitive: false, equals: .isScanned)
        assertRefusal(extras, URL(fileURLWithPath: "/library/extras"), caseSensitive: true, equals: nil)
        assertRefusal(extras, URL(fileURLWithPath: "/library/EXTRAS/Sub"), caseSensitive: false, equals: .inside)
        assertRefusal(extras, URL(fileURLWithPath: "/library/EXTRAS/Sub"), caseSensitive: true, equals: nil)

        let movies = URL(fileURLWithPath: "/Media/Movies")
        assertRefusal(movies, URL(fileURLWithPath: "/media"), caseSensitive: false, equals: .parentOfScanned)
        assertRefusal(movies, URL(fileURLWithPath: "/media"), caseSensitive: true, equals: nil)

        let decomposed = URL(fileURLWithPath: "/library/Cafe\u{0301}")
        assertRefusal(decomposed, URL(fileURLWithPath: "/library/Caf\u{00e9}"), caseSensitive: true, equals: .isScanned)
    }

    func testStatusOrder() {
        let chosen = scratch.appendingPathComponent("Chosen")
        let scanned = scratch.appendingPathComponent("Movies")
        let inside = scanned.appendingPathComponent("Sub")

        assertStatus(.noFolder, ChosenFolderStatus.status(
            chosen: nil,
            scanned: scanned,
            caseSensitive: true,
            exists: { _ in false },
            isWritable: { _ in false },
            displayName: { _ in "IGNORED" }
        ))

        assertStatus(.unavailable(name: "Gone"), ChosenFolderStatus.status(
            chosen: chosen,
            scanned: scanned,
            caseSensitive: true,
            exists: { _ in false },
            isWritable: { _ in true },
            displayName: { _ in "Gone" }
        ))

        assertStatus(.inside, ChosenFolderStatus.status(
            chosen: inside,
            scanned: scanned,
            caseSensitive: true,
            exists: { _ in true },
            isWritable: { _ in false },
            displayName: { _ in "Inside" }
        ))

        assertStatus(.isScanned, ChosenFolderStatus.status(
            chosen: scanned,
            scanned: scanned,
            caseSensitive: false,
            exists: { _ in true },
            isWritable: { _ in true },
            displayName: { _ in "Same" }
        ))

        let parent = scanned.deletingLastPathComponent()
        assertStatus(.parentOfScanned, ChosenFolderStatus.status(
            chosen: parent,
            scanned: scanned,
            caseSensitive: true,
            exists: { _ in true },
            isWritable: { _ in true },
            displayName: { _ in "Parent" }
        ))

        assertStatus(.notWritable(name: "My Folder"), ChosenFolderStatus.status(
            chosen: chosen,
            scanned: scanned,
            caseSensitive: true,
            exists: { _ in true },
            isWritable: { _ in false },
            displayName: { _ in "My Folder" }
        ))

        let ready = ChosenFolderStatus.status(
            chosen: chosen,
            scanned: scanned,
            caseSensitive: true,
            exists: { _ in true },
            isWritable: { _ in true },
            displayName: { _ in "PRETTY" }
        )
        assertReady(ready, root: chosen.appendingPathComponent("Movies"))
    }

    func testStatusSkipsRefusalsWhenScannedIsNil() {
        let chosen = URL(fileURLWithPath: "/library/Movies/Inside")
        let ready = ChosenFolderStatus.status(
            chosen: chosen,
            scanned: nil,
            caseSensitive: true,
            exists: { _ in true },
            isWritable: { _ in true },
            displayName: { _ in "Name" }
        )
        assertReady(ready, root: chosen)

        let blocked = ChosenFolderStatus.status(
            chosen: chosen,
            scanned: nil,
            caseSensitive: true,
            exists: { _ in true },
            isWritable: { _ in false },
            displayName: { _ in "Name" }
        )
        assertStatus(.notWritable(name: "Name"), blocked)
    }

    func testStatusCreatesNothingOnDisk() {
        let missing = scratch.appendingPathComponent("not-created")
        let status = ChosenFolderStatus.status(
            chosen: missing,
            scanned: scratch.appendingPathComponent("Movies"),
            caseSensitive: true,
            exists: { _ in true },
            isWritable: { _ in true },
            displayName: { $0.lastPathComponent }
        )
        assertReady(status, root: missing.appendingPathComponent("Movies"))
        XCTAssertFalse(FileManager.default.fileExists(atPath: missing.path))

        _ = ChosenFolderStatus.status(
            chosen: missing,
            scanned: nil,
            caseSensitive: true,
            exists: { _ in false },
            isWritable: { _ in false },
            displayName: { _ in "missing" }
        )
        XCTAssertFalse(FileManager.default.fileExists(atPath: missing.path))
    }

    func testDestinationBytesNeeded() {
        let chosen = URL(fileURLWithPath: "/chosen")
        let same = URL(fileURLWithPath: "/same/a.mkv")
        let other = URL(fileURLWithPath: "/other/a.mkv")
        let otherB = URL(fileURLWithPath: "/other/b.mkv")
        let unknown = URL(fileURLWithPath: "/unknown/a.mkv")

        let volumeID: (URL) -> String? = { url in
            if url.path.hasPrefix("/chosen") || url.path.hasPrefix("/same") {
                return "vol-a"
            }
            if url.path.hasPrefix("/other") {
                return "vol-b"
            }
            return nil
        }

        XCTAssertEqual(
            ChosenFolderTarget.destinationBytesNeeded(files: [(url: same, size: 5_000_000)], chosen: chosen, volumeID: volumeID),
            0
        )
        XCTAssertEqual(ChosenFolderTarget.destinationBytesNeeded(files: [], chosen: chosen, volumeID: volumeID), 0)
        XCTAssertEqual(
            ChosenFolderTarget.destinationBytesNeeded(
                files: [(url: other, size: -20), (url: otherB, size: -1)],
                chosen: chosen,
                volumeID: volumeID
            ),
            0
        )
        XCTAssertEqual(
            ChosenFolderTarget.destinationBytesNeeded(files: [(url: other, size: 0)], chosen: chosen, volumeID: volumeID),
            0
        )

        let mixed = ChosenFolderTarget.destinationBytesNeeded(
            files: [
                (url: same, size: 9_000),
                (url: other, size: 1_000),
                (url: unknown, size: 2_000),
                (url: otherB, size: -50)
            ],
            chosen: chosen,
            volumeID: volumeID
        )
        XCTAssertEqual(mixed, OptimizeSpace.bytesNeeded(largestFile: 3_000))
        let once = OptimizeSpace.bytesNeeded(largestFile: 3_000)
        let apart = OptimizeSpace.bytesNeeded(largestFile: 1_000) + OptimizeSpace.bytesNeeded(largestFile: 2_000)
        XCTAssertNotEqual(once, apart)
        XCTAssertEqual(mixed, once)

        let bothUnknown = ChosenFolderTarget.destinationBytesNeeded(
            files: [(url: unknown, size: 100)],
            chosen: chosen,
            volumeID: { _ in nil }
        )
        XCTAssertEqual(bothUnknown, OptimizeSpace.bytesNeeded(largestFile: 100))

        let chosenUnknown = ChosenFolderTarget.destinationBytesNeeded(
            files: [(url: same, size: 100)],
            chosen: chosen,
            volumeID: { url in url.path.hasPrefix("/same") ? "vol-a" : nil }
        )
        XCTAssertEqual(chosenUnknown, OptimizeSpace.bytesNeeded(largestFile: 100))

        let saturated = ChosenFolderTarget.destinationBytesNeeded(
            files: [(url: other, size: Int64.max), (url: otherB, size: Int64.max)],
            chosen: chosen,
            volumeID: volumeID
        )
        XCTAssertEqual(saturated, Int64.max)
    }

    func testChosenFolderRecordRoundTrip() throws {
        let suite = "ChosenFolderRecord-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
        defer { defaults.removePersistentDomain(forName: suite) }

        XCTAssertNil(ChosenFolderRecord.load(from: defaults))

        defaults.set(Data([9]), forKey: "originalsChosenFolderBookmark")
        XCTAssertNil(ChosenFolderRecord.load(from: defaults))

        let saved = ChosenFolderRecord(path: "/tmp/chosen", bookmark: Data([1, 2, 3]))
        saved.save(to: defaults)
        XCTAssertEqual(ChosenFolderRecord.load(from: defaults), saved)
        XCTAssertEqual(defaults.string(forKey: "originalsChosenFolderPath"), "/tmp/chosen")
        XCTAssertEqual(defaults.data(forKey: "originalsChosenFolderBookmark"), Data([1, 2, 3]))

        let data = try JSONEncoder().encode(saved)
        XCTAssertEqual(try JSONDecoder().decode(ChosenFolderRecord.self, from: data), saved)

        let cleared = ChosenFolderRecord(path: "/tmp/chosen2", bookmark: nil)
        cleared.save(to: defaults)
        XCTAssertEqual(ChosenFolderRecord.load(from: defaults), cleared)
        XCTAssertNil(defaults.data(forKey: "originalsChosenFolderBookmark"))

        defaults.removeObject(forKey: "originalsChosenFolderBookmark")
        defaults.set("/only/path", forKey: "originalsChosenFolderPath")
        XCTAssertEqual(ChosenFolderRecord.load(from: defaults), ChosenFolderRecord(path: "/only/path", bookmark: nil))

        defaults.removeObject(forKey: "originalsChosenFolderPath")
        XCTAssertNil(ChosenFolderRecord.load(from: defaults))
    }

    private func assertRefusal(
        _ scanned: URL,
        _ chosen: URL,
        caseSensitive: Bool,
        equals expected: ChosenFolderRefusal?,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let got = ChosenFolderRefusal.refusal(scanned: scanned, chosen: chosen, caseSensitive: caseSensitive)
        switch (got, expected) {
        case (nil, nil), (.isScanned?, .isScanned?), (.inside?, .inside?), (.parentOfScanned?, .parentOfScanned?):
            break
        default:
            XCTFail("expected \(String(describing: expected)), got \(String(describing: got))", file: file, line: line)
        }
    }

    private func assertStatus(
        _ expected: ChosenFolderStatus,
        _ got: ChosenFolderStatus,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        switch (expected, got) {
        case (.noFolder, .noFolder), (.inside, .inside), (.isScanned, .isScanned), (.parentOfScanned, .parentOfScanned):
            break
        case (.unavailable(let expectedName), .unavailable(let gotName)),
             (.notWritable(let expectedName), .notWritable(let gotName)):
            XCTAssertEqual(expectedName, gotName, file: file, line: line)
        default:
            XCTFail("expected \(expected), got \(got)", file: file, line: line)
        }
    }

    private func assertReady(
        _ got: ChosenFolderStatus,
        root: URL,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        guard case .ready(let destinationRoot) = got else {
            XCTFail("expected ready, got \(got)", file: file, line: line)
            return
        }
        XCTAssertEqual(destinationRoot.standardizedFileURL.path, root.standardizedFileURL.path, file: file, line: line)
    }
}
