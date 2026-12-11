import Foundation
import XCTest
@testable import CueFluxCore

final class ChosenFolderMoveTests: XCTestCase {
    private var scratch: URL!

    override func setUpWithError() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("chosen-folder-move-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        scratch = url
    }

    override func tearDownWithError() throws {
        if let scratch {
            try? FileManager.default.removeItem(at: scratch)
        }
        scratch = nil
    }

    func testSameVolumeMoveKeepsLayoutAndSwapsTemp() throws {
        let chosen = try makeDirectory("Chosen")
        let sentinel = chosen.appendingPathComponent(".sentinel")
        try Data("keep".utf8).write(to: sentinel)
        let original = try makeFile("scan/Films/Comedy/clip.mkv", contents: "ORIGINAL")
        let temp = try makeFile("temp-optimized.mkv", contents: "OPTIMIZED")
        var copied = 0
        var replaced = 0

        try perform(
            original: original,
            temp: temp,
            chosenFolder: chosen,
            relativeDirectory: ["Films", "Comedy"],
            fileName: "clip.mkv",
            sameVolume: { left, right in
                XCTAssertEqual(left, original)
                XCTAssertEqual(right, chosen)
                return true
            },
            copyItem: { _, _ in copied += 1 },
            replaceItem: { _, _ in replaced += 1 }
        )

        let final = chosen.appendingPathComponent("Films/Comedy/clip.mkv")
        XCTAssertEqual(try Data(contentsOf: final), Data("ORIGINAL".utf8))
        XCTAssertEqual(try Data(contentsOf: original), Data("OPTIMIZED".utf8))
        XCTAssertFalse(exists(temp))
        XCTAssertFalse(exists(chosen.appendingPathComponent("Films/Comedy/.clip.mkv.cueflux-partial")))
        XCTAssertEqual(try Data(contentsOf: sentinel), Data("keep".utf8))
        XCTAssertEqual(copied, 0)
        XCTAssertEqual(replaced, 0)
        XCTAssertFalse(exists(scratch.appendingPathComponent("Films")))
    }

    func testTwoScannedRootsWithTheSameNameClash() throws {
        let chosen = try makeDirectory("Chosen")
        let firstOriginal = try makeFile("one/clip.mkv", contents: "ONE")
        let firstTemp = try makeFile("one-temp.mkv", contents: "ONE-NEW")
        let secondOriginal = try makeFile("two/clip.mkv", contents: "TWO")
        let secondTemp = try makeFile("two-temp.mkv", contents: "TWO-NEW")

        try perform(
            original: firstOriginal,
            temp: firstTemp,
            chosenFolder: chosen,
            relativeDirectory: ["Holiday"],
            fileName: "clip.mkv",
            sameVolume: { _, _ in true }
        )
        try perform(
            original: secondOriginal,
            temp: secondTemp,
            chosenFolder: chosen,
            relativeDirectory: ["Holiday"],
            fileName: "clip.mkv",
            sameVolume: { _, _ in true }
        )

        XCTAssertEqual(try Data(contentsOf: chosen.appendingPathComponent("Holiday/clip.mkv")), Data("ONE".utf8))
        XCTAssertEqual(try Data(contentsOf: chosen.appendingPathComponent("Holiday/clip (2).mkv")), Data("TWO".utf8))
        XCTAssertEqual(try Data(contentsOf: firstOriginal), Data("ONE-NEW".utf8))
        XCTAssertEqual(try Data(contentsOf: secondOriginal), Data("TWO-NEW".utf8))
    }

    func testCrossVolumeCopiesChecksSizeSwapsAndRemovesPartial() throws {
        let chosen = try makeDirectory("Chosen")
        try FileManager.default.createDirectory(at: chosen.appendingPathComponent("Films"), withIntermediateDirectories: true)
        let partial = chosen.appendingPathComponent("Films/.clip.mkv.cueflux-partial")
        try Data("stale".utf8).write(to: partial)
        let original = try makeFile("scan/clip.mkv", contents: "ORIGINAL-BYTES")
        let temp = try makeFile("temp-optimized.mkv", contents: "OPTIMIZED-BYTES")
        var partialURL: URL?
        var replacedOriginal: URL?
        var replacedTemp: URL?

        try perform(
            original: original,
            temp: temp,
            chosenFolder: chosen,
            relativeDirectory: ["Films"],
            fileName: "clip.mkv",
            sameVolume: { _, _ in false },
            copyItem: { source, destination in
                partialURL = destination
                try FileManager.default.copyItem(at: source, to: destination)
            },
            replaceItem: { target, source in
                replacedOriginal = target
                replacedTemp = source
                try self.swapFile(source, onto: target)
            }
        )

        let final = chosen.appendingPathComponent("Films/clip.mkv")
        XCTAssertEqual(partialURL, partial)
        XCTAssertEqual(replacedOriginal, original)
        XCTAssertEqual(replacedTemp, temp)
        XCTAssertEqual(try Data(contentsOf: final), Data("ORIGINAL-BYTES".utf8))
        XCTAssertEqual(try Data(contentsOf: original), Data("OPTIMIZED-BYTES".utf8))
        XCTAssertFalse(exists(partial))
        XCTAssertFalse(exists(temp))
    }

    func testCopyFailureLeavesOriginalAndKeepsPreexistingFinal() throws {
        let chosen = try makeDirectory("Chosen")
        let directory = chosen.appendingPathComponent("Films")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let kept = directory.appendingPathComponent("clip.mkv")
        let keptNext = directory.appendingPathComponent("clip (2).mkv")
        try Data("KEEP".utf8).write(to: kept)
        try Data("KEEP-2".utf8).write(to: keptNext)
        let original = try makeFile("scan/clip.mkv", contents: "ORIGINAL")
        let temp = try makeFile("temp-optimized.mkv", contents: "OPTIMIZED")

        try expectError(
            .failed(displayName: "Pretty", reason: "copy exploded"),
            from: {
                try self.perform(
                    original: original,
                    temp: temp,
                    chosenFolder: chosen,
                    relativeDirectory: ["Films"],
                    fileName: "clip.mkv",
                    displayName: "Pretty",
                    sameVolume: { _, _ in false },
                    copyItem: { _, _ in throw MoveBoom(message: "copy exploded") }
                )
            }
        )

        XCTAssertEqual(try Data(contentsOf: original), Data("ORIGINAL".utf8))
        XCTAssertEqual(try Data(contentsOf: kept), Data("KEEP".utf8))
        XCTAssertEqual(try Data(contentsOf: keptNext), Data("KEEP-2".utf8))
        XCTAssertFalse(exists(temp))
        XCTAssertFalse(exists(directory.appendingPathComponent(".clip.mkv.cueflux-partial")))
        XCTAssertFalse(exists(directory.appendingPathComponent("clip (3).mkv")))
    }

    func testSizeMismatchLeavesOriginalRemovesPartialAndKeepsPreexistingFinal() throws {
        let chosen = try makeDirectory("Chosen")
        let directory = chosen.appendingPathComponent("Films")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let kept = directory.appendingPathComponent("clip.mkv")
        try Data("KEEP".utf8).write(to: kept)
        let original = try makeFile("scan/clip.mkv", contents: "ORIGINAL-BYTES")
        let temp = try makeFile("temp-optimized.mkv", contents: "OPTIMIZED")
        var moved = 0

        try expectError(
            .failed(displayName: "Pretty", reason: "The copied file size did not match the original."),
            from: {
                try self.perform(
                    original: original,
                    temp: temp,
                    chosenFolder: chosen,
                    relativeDirectory: ["Films"],
                    fileName: "clip.mkv",
                    displayName: "Pretty",
                    sameVolume: { _, _ in false },
                    copyItem: { _, destination in
                        try Data("no".utf8).write(to: destination)
                    },
                    moveItem: { _, _ in moved += 1 }
                )
            }
        )

        XCTAssertEqual(moved, 0)
        XCTAssertEqual(try Data(contentsOf: original), Data("ORIGINAL-BYTES".utf8))
        XCTAssertEqual(try Data(contentsOf: kept), Data("KEEP".utf8))
        XCTAssertFalse(exists(temp))
        XCTAssertFalse(exists(directory.appendingPathComponent(".clip.mkv.cueflux-partial")))
        XCTAssertFalse(exists(directory.appendingPathComponent("clip (2).mkv")))
    }

    func testReplaceFailureDeletesFinalOnlyWhenThisCallCreatedIt() throws {
        let chosen = try makeDirectory("Chosen")
        let directory = chosen.appendingPathComponent("Films")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let kept = directory.appendingPathComponent("clip.mkv")
        try Data("KEEP".utf8).write(to: kept)
        let original = try makeFile("scan/clip.mkv", contents: "ORIGINAL-BYTES")
        let temp = try makeFile("temp-optimized.mkv", contents: "OPTIMIZED")

        try expectError(
            .failed(displayName: "Pretty", reason: "replace failed"),
            from: {
                try self.perform(
                    original: original,
                    temp: temp,
                    chosenFolder: chosen,
                    relativeDirectory: ["Films"],
                    fileName: "clip.mkv",
                    displayName: "Pretty",
                    sameVolume: { _, _ in false },
                    copyItem: { source, destination in
                        try FileManager.default.copyItem(at: source, to: destination)
                    },
                    replaceItem: { _, _ in throw MoveBoom(message: "replace failed") }
                )
            }
        )

        XCTAssertEqual(try Data(contentsOf: original), Data("ORIGINAL-BYTES".utf8))
        XCTAssertEqual(try Data(contentsOf: kept), Data("KEEP".utf8))
        XCTAssertFalse(exists(directory.appendingPathComponent("clip (2).mkv")))
        XCTAssertFalse(exists(directory.appendingPathComponent(".clip.mkv.cueflux-partial")))
        XCTAssertFalse(exists(temp))
    }

    func testMissingChosenFolderDeletesTempAndCreatesNothing() throws {
        let chosen = scratch.appendingPathComponent("Missing")
        let original = try makeFile("scan/clip.mkv", contents: "ORIGINAL")
        let temp = try makeFile("temp-optimized.mkv", contents: "OPTIMIZED")

        try expectError(
            .destinationMissing(displayName: "Pretty"),
            from: {
                try self.perform(
                    original: original,
                    temp: temp,
                    chosenFolder: chosen,
                    relativeDirectory: ["Films", "Comedy"],
                    fileName: "clip.mkv",
                    displayName: "Pretty",
                    sameVolume: { _, _ in true }
                )
            }
        )

        XCTAssertFalse(exists(chosen))
        XCTAssertFalse(exists(scratch.appendingPathComponent("Films")))
        XCTAssertEqual(try Data(contentsOf: original), Data("ORIGINAL".utf8))
        XCTAssertFalse(exists(temp))
    }

    func testFileAtChosenFolderIsDestinationMissing() throws {
        let chosen = scratch.appendingPathComponent("not-a-folder")
        try Data("file".utf8).write(to: chosen)
        let original = try makeFile("scan/clip.mkv", contents: "ORIGINAL")
        let temp = try makeFile("temp-optimized.mkv", contents: "OPTIMIZED")

        try expectError(
            .destinationMissing(displayName: "Pretty"),
            from: {
                try self.perform(
                    original: original,
                    temp: temp,
                    chosenFolder: chosen,
                    relativeDirectory: ["Films"],
                    fileName: "clip.mkv",
                    displayName: "Pretty",
                    sameVolume: { _, _ in true }
                )
            }
        )

        XCTAssertEqual(try Data(contentsOf: chosen), Data("file".utf8))
        XCTAssertEqual(try Data(contentsOf: original), Data("ORIGINAL".utf8))
        XCTAssertFalse(exists(temp))
    }

    func testLayoutIsCreatedOnlyBeneathTheChosenFolder() throws {
        let chosen = try makeDirectory("Chosen")
        let sentinel = chosen.appendingPathComponent(".sentinel")
        try Data("keep".utf8).write(to: sentinel)
        let kept = chosen.appendingPathComponent("Kept")
        try FileManager.default.createDirectory(at: kept, withIntermediateDirectories: true)
        try Data("marker".utf8).write(to: kept.appendingPathComponent("marker.txt"))

        let created = try ChosenFolderMove.layoutDirectory(under: chosen, components: ["Kept", "Deep"])
        XCTAssertEqual(created.standardizedFileURL.path, kept.appendingPathComponent("Deep").standardizedFileURL.path)
        XCTAssertEqual(try Data(contentsOf: sentinel), Data("keep".utf8))
        XCTAssertEqual(try Data(contentsOf: kept.appendingPathComponent("marker.txt")), Data("marker".utf8))
        XCTAssertTrue(exists(kept.appendingPathComponent("Deep")))

        let empty = try ChosenFolderMove.layoutDirectory(under: chosen, components: [])
        XCTAssertEqual(empty.standardizedFileURL.path, chosen.standardizedFileURL.path)
        XCTAssertEqual(try Data(contentsOf: sentinel), Data("keep".utf8))
    }

    func testLayoutRejectsDotDotSlashAndFileWhereAFolderGoes() throws {
        let chosen = try makeDirectory("Chosen")
        let blocked = chosen.appendingPathComponent("blocked")
        try Data("file".utf8).write(to: blocked)
        let original = try makeFile("scan/clip.mkv", contents: "ORIGINAL")
        let temp = try makeFile("temp-optimized.mkv", contents: "OPTIMIZED")

        try expectLayout("..", message: "The destination path left the chosen folder.")
        try expectLayout("a/b", message: "The destination path left the chosen folder.")
        try expectLayout("blocked", message: "A file is where a folder needs to go.")
        XCTAssertEqual(try Data(contentsOf: blocked), Data("file".utf8))
        XCTAssertFalse(exists(scratch.appendingPathComponent("a")))
        XCTAssertFalse(exists(chosen.deletingLastPathComponent().appendingPathComponent("Chosen-sibling")))

        try expectError(
            .failed(displayName: "Pretty", reason: "The destination path left the chosen folder."),
            from: {
                try self.perform(
                    original: original,
                    temp: temp,
                    chosenFolder: chosen,
                    relativeDirectory: [".."],
                    fileName: "clip.mkv",
                    displayName: "Pretty",
                    sameVolume: { _, _ in true }
                )
            }
        )
        XCTAssertEqual(try Data(contentsOf: original), Data("ORIGINAL".utf8))
        XCTAssertFalse(exists(temp))
    }

    func testSymlinkLayoutCannotEscapeTheChosenFolder() throws {
        let chosen = try makeDirectory("Chosen")
        let outside = try makeDirectory("outside")
        try FileManager.default.createSymbolicLink(
            atPath: chosen.appendingPathComponent("escape").path,
            withDestinationPath: outside.path
        )

        try expectLayout("escape", message: "The destination path left the chosen folder.")
        XCTAssertFalse(exists(outside.appendingPathComponent("child")))
    }

    func testSameVolumeSecondMoveRestoresOriginalAndDeletesTemp() throws {
        let chosen = try makeDirectory("Chosen")
        let original = try makeFile("scan/clip.mkv", contents: "ORIGINAL")
        let temp = try makeFile("temp-optimized.mkv", contents: "OPTIMIZED")
        var step = 0

        try expectError(
            .failed(displayName: "Pretty", reason: "second move failed"),
            from: {
                try self.perform(
                    original: original,
                    temp: temp,
                    chosenFolder: chosen,
                    relativeDirectory: ["Films"],
                    fileName: "clip.mkv",
                    displayName: "Pretty",
                    sameVolume: { _, _ in true },
                    moveItem: { source, destination in
                        step += 1
                        if step == 2 {
                            throw ReplaceFailure(reason: "second move failed")
                        }
                        try FileManager.default.moveItem(at: source, to: destination)
                    }
                )
            }
        )

        XCTAssertEqual(step, 3)
        XCTAssertEqual(try Data(contentsOf: original), Data("ORIGINAL".utf8))
        XCTAssertFalse(exists(temp))
        XCTAssertFalse(exists(chosen.appendingPathComponent("Films/clip.mkv")))
    }

    func testSameVolumeFirstMoveFailureDeletesTemp() throws {
        let chosen = try makeDirectory("Chosen")
        let original = try makeFile("scan/clip.mkv", contents: "ORIGINAL")
        let temp = try makeFile("temp-optimized.mkv", contents: "OPTIMIZED")

        try expectError(
            .failed(displayName: "Pretty", reason: "first move failed"),
            from: {
                try self.perform(
                    original: original,
                    temp: temp,
                    chosenFolder: chosen,
                    relativeDirectory: ["Films"],
                    fileName: "clip.mkv",
                    displayName: "Pretty",
                    sameVolume: { _, _ in true },
                    moveItem: { _, _ in throw ReplaceFailure(reason: "first move failed") }
                )
            }
        )

        XCTAssertEqual(try Data(contentsOf: original), Data("ORIGINAL".utf8))
        XCTAssertFalse(exists(temp))
        XCTAssertFalse(exists(chosen.appendingPathComponent("Films/clip.mkv")))
    }

    func testFailureReasonPrefersReplaceFailureAndTrimsLocalizedText() throws {
        let chosen = try makeDirectory("Chosen")
        let original = try makeFile("scan/clip.mkv", contents: "ORIGINAL")
        let temp = try makeFile("temp-optimized.mkv", contents: "OPTIMIZED")
        let blankTemp = try makeFile("blank-temp.mkv", contents: "OPTIMIZED")

        try expectError(
            .failed(displayName: "Pretty", reason: "raw reason"),
            from: {
                try self.perform(
                    original: original,
                    temp: temp,
                    chosenFolder: chosen,
                    relativeDirectory: [],
                    fileName: "clip.mkv",
                    displayName: "Pretty",
                    sameVolume: { _, _ in true },
                    moveItem: { _, _ in throw ReplaceFailure(reason: "raw reason") }
                )
            }
        )
        try expectError(
            .failed(displayName: "Pretty", reason: "The move failed."),
            from: {
                try self.perform(
                    original: original,
                    temp: blankTemp,
                    chosenFolder: chosen,
                    relativeDirectory: [],
                    fileName: "other.mkv",
                    displayName: "Pretty",
                    sameVolume: { _, _ in false },
                    copyItem: { _, _ in throw ReplaceFailure(reason: "   ") }
                )
            }
        )

        let spacedTemp = try makeFile("spaced-temp.mkv", contents: "OPTIMIZED")
        try expectError(
            .failed(displayName: "Pretty", reason: "spaced"),
            from: {
                try self.perform(
                    original: original,
                    temp: spacedTemp,
                    chosenFolder: chosen,
                    relativeDirectory: [],
                    fileName: "third.mkv",
                    displayName: "Pretty",
                    sameVolume: { _, _ in false },
                    copyItem: { _, _ in throw MoveBoom(message: "  spaced  ") }
                )
            }
        )
    }

    func testRefusesVolumeCreation() {
        XCTAssertTrue(ChosenFolderMove.refusesVolumeCreation(URL(fileURLWithPath: "/Volumes")))
        XCTAssertTrue(ChosenFolderMove.refusesVolumeCreation(URL(fileURLWithPath: "/Volumes/X")))
        XCTAssertFalse(ChosenFolderMove.refusesVolumeCreation(URL(fileURLWithPath: "/Volumes/X/Y")))
        XCTAssertFalse(ChosenFolderMove.refusesVolumeCreation(URL(fileURLWithPath: "/tmp")))
    }

    func testLayoutRefusesCreatingVolumes() throws {
        let volumes = URL(fileURLWithPath: "/Volumes")
        let existed = exists(volumes)
        defer {
            if !existed {
                try? FileManager.default.removeItem(at: volumes)
            }
        }

        XCTAssertThrowsError(try ChosenFolderMove.layoutDirectory(under: URL(fileURLWithPath: "/"), components: ["Volumes"])) { error in
            XCTAssertEqual((error as? ChosenFolderLocalFailure)?.message, "Refusing to create a folder under /Volumes.")
        }
        if !existed {
            XCTAssertFalse(exists(volumes))
        }
    }

    func testRelativeComponents() throws {
        let root = try makeDirectory("root")
        let nested = root.appendingPathComponent("A/B")
        try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
        let sibling = scratch.appendingPathComponent("root2")
        try FileManager.default.createDirectory(at: sibling, withIntermediateDirectories: true)
        let extras = scratch.appendingPathComponent("Extras")
        let extras2 = scratch.appendingPathComponent("Extras2")
        let real = try makeDirectory("real")
        try FileManager.default.createDirectory(at: real.appendingPathComponent("sub"), withIntermediateDirectories: true)
        let link = scratch.appendingPathComponent("link")
        try FileManager.default.createSymbolicLink(atPath: link.path, withDestinationPath: real.path)
        let outsideLink = scratch.appendingPathComponent("outside-link")
        try FileManager.default.createSymbolicLink(atPath: outsideLink.path, withDestinationPath: sibling.path)

        XCTAssertEqual(ChosenFolderMove.relativeComponents(from: root, to: root), [])
        XCTAssertEqual(ChosenFolderMove.relativeComponents(from: root, to: nested), ["A", "B"])
        XCTAssertEqual(
            ChosenFolderMove.relativeComponents(from: root, to: root.appendingPathComponent("A/../B")),
            ["B"]
        )
        XCTAssertEqual(
            ChosenFolderMove.relativeComponents(from: root, to: root.appendingPathComponent("./child")),
            ["child"]
        )
        XCTAssertNil(ChosenFolderMove.relativeComponents(from: root, to: scratch))
        XCTAssertNil(ChosenFolderMove.relativeComponents(from: root, to: sibling))
        XCTAssertNil(ChosenFolderMove.relativeComponents(from: extras, to: extras2))
        XCTAssertNil(ChosenFolderMove.relativeComponents(from: extras, to: extras2.appendingPathComponent("a")))
        XCTAssertNil(ChosenFolderMove.relativeComponents(from: root, to: root.appendingPathComponent("a/../..")))
        XCTAssertEqual(ChosenFolderMove.relativeComponents(from: link, to: link.appendingPathComponent("sub")), ["sub"])
        XCTAssertNil(ChosenFolderMove.relativeComponents(from: real, to: outsideLink))
    }

    func testDisplayName() {
        XCTAssertEqual(ChosenFolderMove.displayName(of: URL(fileURLWithPath: "/")), "/")
        XCTAssertEqual(ChosenFolderMove.displayName(of: URL(fileURLWithPath: "/tmp/movies")), "movies")
    }

    func testSameVolumeUsesSystemNumber() throws {
        let left = try makeFile("left.txt", contents: "L")
        let right = try makeFile("right.txt", contents: "R")
        XCTAssertTrue(ChosenFolderMove.sameVolume(left, right))
        XCTAssertFalse(
            ChosenFolderMove.sameVolume(
                URL(fileURLWithPath: "/no/such/chosen-folder-a"),
                URL(fileURLWithPath: "/no/such/chosen-folder-b")
            )
        )
    }

    private func perform(
        original: URL,
        temp: URL,
        chosenFolder: URL,
        relativeDirectory: [String],
        fileName: String,
        displayName: String = "Chosen",
        sameVolume: @escaping (URL, URL) -> Bool,
        copyItem: ((URL, URL) throws -> Void)? = nil,
        moveItem: ((URL, URL) throws -> Void)? = nil,
        replaceItem: ((URL, URL) throws -> Void)? = nil
    ) throws {
        let copy = copyItem ?? { try FileManager.default.copyItem(at: $0, to: $1) }
        let move = moveItem ?? { try FileManager.default.moveItem(at: $0, to: $1) }
        let replace = replaceItem ?? { target, source in try self.swapFile(source, onto: target) }
        try ChosenFolderMove.perform(
            original: original,
            temp: temp,
            chosenFolder: chosenFolder,
            relativeDirectory: relativeDirectory,
            fileName: fileName,
            displayName: displayName,
            sameVolume: sameVolume,
            copyItem: copy,
            moveItem: move,
            replaceItem: replace
        )
    }

    private func expectError(
        _ expected: ChosenFolderMoveError,
        from body: () throws -> Void,
        file: StaticString = #filePath,
        line: UInt = #line
    ) throws {
        do {
            try body()
            XCTFail("expected \(expected)", file: file, line: line)
        } catch let error as ChosenFolderMoveError {
            XCTAssertEqual(error, expected, file: file, line: line)
        } catch {
            XCTFail("unexpected error \(error)", file: file, line: line)
        }
    }

    private func expectLayout(
        _ component: String,
        message: String,
        file: StaticString = #filePath,
        line: UInt = #line
    ) throws {
        XCTAssertThrowsError(
            try ChosenFolderMove.layoutDirectory(under: scratch.appendingPathComponent("Chosen"), components: [component]),
            file: file,
            line: line
        ) { error in
            XCTAssertEqual((error as? ChosenFolderLocalFailure)?.message, message, file: file, line: line)
        }
    }

    private func swapFile(_ source: URL, onto target: URL) throws {
        if FileManager.default.fileExists(atPath: target.path) {
            try FileManager.default.removeItem(at: target)
        }
        try FileManager.default.moveItem(at: source, to: target)
    }

    private func makeDirectory(_ name: String) throws -> URL {
        let url = scratch.appendingPathComponent(name, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func makeFile(_ relative: String, contents: String) throws -> URL {
        let url = scratch.appendingPathComponent(relative)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(contents.utf8).write(to: url)
        return url
    }

    private func exists(_ url: URL) -> Bool {
        FileManager.default.fileExists(atPath: url.path)
    }
}

private struct MoveBoom: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}
