import XCTest
@testable import CueFluxMojaveCore

final class AnotherFolderMoveTests: XCTestCase {
    func testSameVolumeMoveKeepsScannedLayoutAndSwapsTheTempIn() throws {
        let root = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let season = try makeDirectory(root.appendingPathComponent("Cheers").appendingPathComponent("Season 01"))
        let original = try write("episode.mkv", in: season, contents: "original-bytes")
        let temp = try write("episode.mkv.cueflux-temp", in: season, contents: "optimized-bytes")
        let chosen = try makeDirectory(root.appendingPathComponent("Plex Archive"))
        let marker = try write(".keep", in: chosen, contents: "marker")
        let target = AnotherFolderTarget(scannedRoot: root.appendingPathComponent("Cheers"), chosenFolder: chosen, caseSensitive: true)

        let kind = try replace(original: original, temp: temp, destination: target, sameVolume: true)
        XCTAssertEqual(kind, .anotherFolder)

        let parked = chosen
            .appendingPathComponent("Cheers")
            .appendingPathComponent("Season 01")
            .appendingPathComponent("episode.mkv")
        XCTAssertEqual(try Data(contentsOf: parked), Data("original-bytes".utf8))
        XCTAssertEqual(try Data(contentsOf: original), Data("optimized-bytes".utf8))
        XCTAssertFalse(FileManager.default.fileExists(atPath: temp.path))
        XCTAssertEqual(try Data(contentsOf: marker), Data("marker".utf8))
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent("Season 01").path))
        XCTAssertTrue(directoryExists(chosen.appendingPathComponent("Cheers")))
        XCTAssertTrue(directoryExists(chosen.appendingPathComponent("Cheers").appendingPathComponent("Season 01")))
        try assertNoPartial(under: chosen)
    }

    func testTwoScannedRootsNamedMoviesMergeAndClash() throws {
        let root = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let moviesA = try makeDirectory(root.appendingPathComponent("a").appendingPathComponent("MOVIES"))
        let moviesB = try makeDirectory(root.appendingPathComponent("b").appendingPathComponent("MOVIES"))
        let first = try write("movie.mkv", in: moviesA, contents: "first-original")
        let firstTemp = try write("movie.mkv.cueflux-temp", in: moviesA, contents: "first-optimized")
        let second = try write("movie.mkv", in: moviesB, contents: "second-original")
        let secondTemp = try write("movie.mkv.cueflux-temp", in: moviesB, contents: "second-optimized")
        let chosen = try makeDirectory(root.appendingPathComponent("Chosen"))
        let targetA = AnotherFolderTarget(scannedRoot: moviesA, chosenFolder: chosen, caseSensitive: true)
        let targetB = AnotherFolderTarget(scannedRoot: moviesB, chosenFolder: chosen, caseSensitive: true)

        XCTAssertEqual(try replace(original: first, temp: firstTemp, destination: targetA, sameVolume: true), .anotherFolder)
        XCTAssertEqual(try replace(original: second, temp: secondTemp, destination: targetB, sameVolume: true), .anotherFolder)

        let parked = chosen.appendingPathComponent("MOVIES").appendingPathComponent("movie.mkv")
        let clash = chosen.appendingPathComponent("MOVIES").appendingPathComponent("movie (2).mkv")
        XCTAssertEqual(try Data(contentsOf: parked), Data("first-original".utf8))
        XCTAssertEqual(try Data(contentsOf: clash), Data("second-original".utf8))
        XCTAssertEqual(try Data(contentsOf: first), Data("first-optimized".utf8))
        XCTAssertEqual(try Data(contentsOf: second), Data("second-optimized".utf8))
        XCTAssertFalse(FileManager.default.fileExists(atPath: chosen.appendingPathComponent("MOVIES").appendingPathComponent("movie (3).mkv").path))
    }

    func testCrossVolumeCopyChecksSizeThenSwapsAndRemovesThePartial() throws {
        let root = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let season = try makeDirectory(root.appendingPathComponent("Cheers").appendingPathComponent("Season 01"))
        let original = try write("episode.mkv", in: season, contents: "original-bytes")
        let temp = try write("episode.mkv.cueflux-temp", in: season, contents: "optimized-bytes")
        let chosen = try makeDirectory(root.appendingPathComponent("Plex Archive"))
        let target = AnotherFolderTarget(scannedRoot: root.appendingPathComponent("Cheers"), chosenFolder: chosen, caseSensitive: true)
        var didCopy = false

        let kind = try replace(
            original: original,
            temp: temp,
            destination: target,
            sameVolume: false,
            swap: true,
            copyItem: { source, partial in
                didCopy = true
                try FileManager.default.copyItem(at: source, to: partial)
            }
        )
        XCTAssertEqual(kind, .anotherFolder)
        XCTAssertTrue(didCopy)
        let parked = chosen
            .appendingPathComponent("Cheers")
            .appendingPathComponent("Season 01")
            .appendingPathComponent("episode.mkv")
        XCTAssertEqual(try Data(contentsOf: parked), Data("original-bytes".utf8))
        XCTAssertEqual(try Data(contentsOf: original), Data("optimized-bytes".utf8))
        XCTAssertFalse(FileManager.default.fileExists(atPath: temp.path))
        try assertNoPartial(under: root)
    }

    func testCopyThrowAndSizeMismatchLeaveTheOriginalAndRemovePartialAndTemp() throws {
        let thrown = try assertCopyFailure(folderName: "throw-folder") { _, partial in
            try Data("partial".utf8).write(to: partial)
            throw ReplaceFailure(reason: "copy failed")
        }
        XCTAssertEqual(
            thrown,
            OptimizeFailure.anotherFolderMoveFailed(displayName: "throw-folder", reason: "copy failed")
        )

        let mismatch = try assertCopyFailure(folderName: "mismatch-folder") { _, partial in
            try Data("short".utf8).write(to: partial)
        }
        XCTAssertEqual(
            mismatch,
            OptimizeFailure.anotherFolderMoveFailed(
                displayName: "mismatch-folder",
                reason: "The copied file size did not match the original."
            )
        )
    }

    func testMissingChosenFolderCreatesNothing() throws {
        let root = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let season = try makeDirectory(root.appendingPathComponent("Cheers").appendingPathComponent("Season 01"))
        let original = try write("episode.mkv", in: season, contents: "original-bytes")
        let temp = try write("episode.mkv.cueflux-temp", in: season, contents: "optimized-bytes")
        let chosen = root.appendingPathComponent("Plex Archive")
        let before = try listed(root)
        let target = AnotherFolderTarget(scannedRoot: root.appendingPathComponent("Cheers"), chosenFolder: chosen, caseSensitive: true)

        XCTAssertThrowsError(try replace(original: original, temp: temp, destination: target, sameVolume: true)) { error in
            XCTAssertEqual(
                error as? OptimizeFailure,
                OptimizeFailure.anotherFolderUnavailable(displayName: "Plex Archive")
            )
            XCTAssertEqual((error as? OptimizeFailure)?.tag, OptimizeFailureTag.replace)
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: chosen.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: chosen.appendingPathComponent("Cheers").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: temp.path))
        XCTAssertEqual(try Data(contentsOf: original), Data("original-bytes".utf8))
        XCTAssertEqual(try listed(root), before.filter { $0 != "Cheers/Season 01/episode.mkv.cueflux-temp" })
    }

    func testChosenFolderExistsAndLayoutIsCreatedOnlyBeneathIt() throws {
        let root = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let season = try makeDirectory(root.appendingPathComponent("Library").appendingPathComponent("Season 01"))
        let original = try write("episode.mkv", in: season, contents: "original-bytes")
        let temp = try write("episode.mkv.cueflux-temp", in: season, contents: "optimized-bytes")
        let chosen = try makeDirectory(root.appendingPathComponent("Archive"))
        let target = AnotherFolderTarget(scannedRoot: root.appendingPathComponent("Library"), chosenFolder: chosen, caseSensitive: true)
        let parentBefore = try FileManager.default.contentsOfDirectory(atPath: root.path).sorted()

        _ = try replace(original: original, temp: temp, destination: target, sameVolume: true)

        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: root.path).sorted(), parentBefore)
        let created = try FileManager.default.contentsOfDirectory(atPath: chosen.path)
        XCTAssertEqual(created, ["Library"])
        XCTAssertTrue(directoryExists(chosen.appendingPathComponent("Library").appendingPathComponent("Season 01")))
        XCTAssertFalse(directoryExists(root.appendingPathComponent("Archive").appendingPathComponent("Archive")))
    }

    func testSameVolumeFailureMovesTheOriginalBackAndDeletesTheTemp() throws {
        let root = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = try makeDirectory(root.appendingPathComponent("Cheers"))
        let original = try write("episode.mkv", in: folder, contents: "original-bytes")
        let temp = try write("episode.mkv.cueflux-temp", in: folder, contents: "optimized-bytes")
        let chosen = try makeDirectory(root.appendingPathComponent("Archive"))
        let target = AnotherFolderTarget(scannedRoot: folder, chosenFolder: chosen, caseSensitive: true)
        var moves = 0

        XCTAssertThrowsError(
            try replace(
                original: original,
                temp: temp,
                destination: target,
                sameVolume: true,
                moveItem: { source, dest in
                    moves += 1
                    if moves == 2 {
                        throw ReplaceFailure(reason: "disk full")
                    }
                    try FileManager.default.moveItem(at: source, to: dest)
                }
            )
        ) { error in
            XCTAssertEqual(
                error as? OptimizeFailure,
                OptimizeFailure.anotherFolderMoveFailed(displayName: "Archive", reason: "disk full")
            )
        }
        XCTAssertEqual(try Data(contentsOf: original), Data("original-bytes".utf8))
        XCTAssertFalse(FileManager.default.fileExists(atPath: temp.path))
        XCTAssertFalse(
            FileManager.default.fileExists(
                atPath: chosen.appendingPathComponent("Cheers").appendingPathComponent("episode.mkv").path
            )
        )
    }

    func testVolumeMountsAreNotCreated() {
        XCTAssertTrue(AnotherFolderMove.refusesVolumeCreation(URL(fileURLWithPath: "/Volumes")))
        XCTAssertTrue(AnotherFolderMove.refusesVolumeCreation(URL(fileURLWithPath: "/Volumes/Media")))
        XCTAssertFalse(AnotherFolderMove.refusesVolumeCreation(URL(fileURLWithPath: "/Volumes/Media/Archive")))
        XCTAssertFalse(AnotherFolderMove.refusesVolumeCreation(URL(fileURLWithPath: "/tmp/Archive")))
    }

    private func assertCopyFailure(
        folderName: String,
        copyItem: (URL, URL) throws -> Void
    ) throws -> OptimizeFailure {
        let root = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let scanned = try makeDirectory(root.appendingPathComponent("Cheers"))
        let show = try makeDirectory(scanned.appendingPathComponent("Season 01"))
        let original = try write("episode.mkv", in: show, contents: "original-bytes")
        let temp = try write("episode.mkv.cueflux-temp", in: show, contents: "optimized-bytes")
        let chosen = try makeDirectory(root.appendingPathComponent(folderName))
        let target = AnotherFolderTarget(scannedRoot: scanned, chosenFolder: chosen, caseSensitive: true)
        var caught: OptimizeFailure?
        XCTAssertThrowsError(
            try replace(
                original: original,
                temp: temp,
                destination: target,
                sameVolume: false,
                copyItem: copyItem
            )
        ) { error in
            caught = error as? OptimizeFailure
        }
        XCTAssertEqual(try Data(contentsOf: original), Data("original-bytes".utf8))
        XCTAssertFalse(FileManager.default.fileExists(atPath: temp.path))
        try assertNoPartial(under: root)
        let parked = chosen.appendingPathComponent("Cheers").appendingPathComponent("Season 01").appendingPathComponent("episode.mkv")
        XCTAssertFalse(FileManager.default.fileExists(atPath: parked.path))
        guard let caught else {
            XCTFail("expected OptimizeFailure")
            throw ReplaceFailure(reason: "missing failure")
        }
        return caught
    }

    private func replace(
        original: URL,
        temp: URL,
        destination: AnotherFolderTarget,
        sameVolume: Bool,
        swap: Bool = false,
        copyItem: (URL, URL) throws -> Void = { try FileManager.default.copyItem(at: $0, to: $1) },
        moveItem: (URL, URL) throws -> Void = { try FileManager.default.moveItem(at: $0, to: $1) }
    ) throws -> ReplaceKind {
        try FileReplacer.replace(
            original: original,
            temp: temp,
            originals: .chosenFolder,
            hasTrash: false,
            trash: { url in
                XCTFail("trash should not run")
                return url
            },
            replaceItem: { source, optimized in
                guard swap else {
                    XCTFail("replaceItem should not run")
                    return
                }
                try FileReplacer.swapInPlace(original: source, with: optimized)
            },
            destination: destination,
            sameVolume: { _, _ in sameVolume },
            copyItem: copyItem,
            moveItem: moveItem
        )
    }

    private func makeTempDirectory() throws -> URL {
        let root = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent("cueflux-move-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }

    private func makeDirectory(_ url: URL) throws -> URL {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func write(_ name: String, in directory: URL, contents: String) throws -> URL {
        let url = directory.appendingPathComponent(name)
        try Data(contents.utf8).write(to: url)
        return url
    }

    private func directoryExists(_ url: URL) -> Bool {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) && isDirectory.boolValue
    }

    private func listed(_ url: URL) throws -> [String] {
        try FileManager.default.subpathsOfDirectory(atPath: url.path).sorted()
    }

    private func assertNoPartial(under url: URL) throws {
        let paths = try FileManager.default.subpathsOfDirectory(atPath: url.path)
        XCTAssertFalse(paths.contains { $0.contains("cueflux-partial") })
    }
}
