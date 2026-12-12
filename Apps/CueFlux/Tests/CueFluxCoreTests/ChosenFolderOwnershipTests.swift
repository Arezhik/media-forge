import Foundation
import XCTest
@testable import CueFluxCore

final class ChosenFolderOwnershipTests: XCTestCase {
    private var scratch: URL!

    override func setUpWithError() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("chosen-folder-owner-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        scratch = url
    }

    override func tearDownWithError() throws {
        if let scratch {
            try? FileManager.default.removeItem(at: scratch)
        }
        scratch = nil
    }

    func testFreeBaseName() throws {
        let chosen = try directory("Chosen")
        let scanned = try directory("Movies")
        let plan = target(scanned, chosen, caseSensitive: true).destinationPlan(volumeName: "DISK")
        XCTAssertEqual(plan.baseName, "Movies")
        XCTAssertEqual(plan.resolvedName, "Movies")
        XCTAssertFalse(plan.usesNumberedSibling)
        XCTAssertEqual(
            plan.destinationRoot.standardizedFileURL.path,
            chosen.appendingPathComponent("Movies").standardizedFileURL.path
        )
        XCTAssertFalse(FileManager.default.fileExists(atPath: plan.destinationRoot.path))
    }

    func testOwnMarkerReusesBaseName() throws {
        let chosen = try directory("Chosen")
        let scanned = try directory("Movies")
        let folder = try directory("Movies", under: chosen)
        let owned = target(scanned, chosen, caseSensitive: true)
        try writeMarker(owned.ownerPath, in: folder)
        let plan = owned.destinationPlan(volumeName: "")
        XCTAssertEqual(plan.resolvedName, "Movies")
        XCTAssertFalse(plan.usesNumberedSibling)
        XCTAssertEqual(plan.destinationRoot.standardizedFileURL.path, folder.standardizedFileURL.path)
    }

    func testAnotherOwnersMarkerUsesNumberedSibling() throws {
        let chosen = try directory("Chosen")
        let scanned = try directory("mine", "Movies")
        try writeMarker("/someone/else/Movies", in: try directory("Movies", under: chosen))
        let plan = target(scanned, chosen, caseSensitive: true).destinationPlan(volumeName: "")
        XCTAssertEqual(plan.baseName, "Movies")
        XCTAssertEqual(plan.resolvedName, "Movies (2)")
        XCTAssertTrue(plan.usesNumberedSibling)
        XCTAssertFalse(FileManager.default.fileExists(atPath: chosen.appendingPathComponent("Movies (2)").path))
    }

    func testThirdNameWhenSecondSiblingIsTaken() throws {
        let chosen = try directory("Chosen")
        let scanned = try directory("mine", "Movies")
        try writeMarker("/owners/one", in: try directory("Movies", under: chosen))
        try writeMarker("/owners/two", in: try directory("Movies (2)", under: chosen))
        let plan = target(scanned, chosen, caseSensitive: true).destinationPlan(volumeName: "")
        XCTAssertEqual(plan.resolvedName, "Movies (3)")
        XCTAssertTrue(plan.usesNumberedSibling)
        XCTAssertFalse(FileManager.default.fileExists(atPath: chosen.appendingPathComponent("Movies (3)").path))
    }

    func testOwnMarkerOnNumberedSiblingIsReused() throws {
        let chosen = try directory("Chosen")
        let scanned = try directory("mine", "Movies")
        let owned = target(scanned, chosen, caseSensitive: true)
        try writeMarker("/owners/one", in: try directory("Movies", under: chosen))
        let sibling = try directory("Movies (2)", under: chosen)
        try writeMarker(owned.ownerPath, in: sibling)
        let plan = owned.destinationPlan(volumeName: "")
        XCTAssertEqual(plan.resolvedName, "Movies (2)")
        XCTAssertTrue(plan.usesNumberedSibling)
        XCTAssertEqual(plan.destinationRoot.standardizedFileURL.path, sibling.standardizedFileURL.path)
        XCTAssertTrue(plan.baseTakenByAnotherFolder)
    }

    func testUnmarkedExistingFolderIsAdopted() throws {
        let chosen = try directory("Chosen")
        let scanned = try directory("library", "Movies")
        let folder = try directory("Movies", under: chosen)
        let plan = target(scanned, chosen, caseSensitive: true).destinationPlan(volumeName: "")
        XCTAssertEqual(plan.resolvedName, "Movies")
        XCTAssertFalse(plan.usesNumberedSibling)
        XCTAssertEqual(plan.destinationRoot.standardizedFileURL.path, folder.standardizedFileURL.path)
        XCTAssertNil(ChosenFolderOwnerMarker.read(in: folder))
        XCTAssertFalse(plan.baseTakenByAnotherFolder)
    }

    func testOwnerCompareHonorsCaseSensitivity() throws {
        let chosen = try directory("Chosen")
        let scanned = scratch!.appendingPathComponent("Library/Movies", isDirectory: true)
        let sensitive = target(scanned, chosen, caseSensitive: true)
        let insensitive = target(scanned, chosen, caseSensitive: false)
        let flipped = flipLastComponentCase(sensitive.ownerPath)
        XCTAssertNotEqual(flipped, sensitive.ownerPath)
        try writeMarker(flipped, in: try directory("Movies", under: chosen))

        let caseSensitivePlan = sensitive.destinationPlan(volumeName: "")
        XCTAssertEqual(caseSensitivePlan.resolvedName, "Movies (2)")
        XCTAssertTrue(caseSensitivePlan.usesNumberedSibling)

        let caseInsensitivePlan = insensitive.destinationPlan(volumeName: "")
        XCTAssertEqual(caseInsensitivePlan.resolvedName, "Movies")
        XCTAssertFalse(caseInsensitivePlan.usesNumberedSibling)
    }

    func testRootScannedNameUsesVolumeName() throws {
        let chosen = try directory("Chosen")
        let plan = target(URL(fileURLWithPath: "/"), chosen, caseSensitive: true)
            .destinationPlan(volumeName: "VOL")
        XCTAssertEqual(plan.baseName, "VOL")
        XCTAssertEqual(plan.resolvedName, "VOL")
        XCTAssertFalse(plan.usesNumberedSibling)
        XCTAssertEqual(
            plan.destinationRoot.standardizedFileURL.path,
            chosen.appendingPathComponent("VOL").standardizedFileURL.path
        )
    }

    func testDestinationPlanCreatesNothingOnDisk() throws {
        let before = try FileManager.default.contentsOfDirectory(atPath: scratch.path)
        let untouched = target(
            scratch.appendingPathComponent("Movies"),
            scratch.appendingPathComponent("Chosen"),
            caseSensitive: true
        )
        let created = untouched.destinationPlan(volumeName: "VOL")
        XCTAssertEqual(created.resolvedName, "Movies")
        XCTAssertFalse(created.usesNumberedSibling)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: scratch.path), before)
        XCTAssertFalse(FileManager.default.fileExists(atPath: created.destinationRoot.path))

        let chosen = try directory("Chosen")
        try writeMarker("/other/Movies", in: try directory("Movies", under: chosen))
        _ = try directory("library", "Movies")
        let snapshot = try FileManager.default.subpathsOfDirectory(atPath: scratch.path).sorted()
        let numbered = target(scratch.appendingPathComponent("library/Movies"), chosen, caseSensitive: true)
            .destinationPlan(volumeName: "")
        XCTAssertEqual(numbered.resolvedName, "Movies (2)")
        XCTAssertEqual(try FileManager.default.subpathsOfDirectory(atPath: scratch.path).sorted(), snapshot)
    }

    func testStatusAndDestinationFollowResolvedRoot() throws {
        let chosen = try directory("Chosen")
        let scanned = try directory("a", "Movies")
        try writeMarker("/other/library/Movies", in: try directory("Movies", under: chosen))
        let owned = target(scanned, chosen, caseSensitive: true)
        let plan = owned.destinationPlan(volumeName: "VOL")
        let placed = owned.destination(for: scanned.appendingPathComponent("clip.mkv"), volumeName: "VOL")
        XCTAssertEqual(
            placed?.standardizedFileURL.path,
            plan.destinationRoot.appendingPathComponent("clip.mkv").standardizedFileURL.path
        )

        let status = ChosenFolderStatus.status(
            chosen: chosen,
            scanned: scanned,
            caseSensitive: true,
            exists: { FileManager.default.fileExists(atPath: $0.path) },
            isWritable: { _ in true },
            displayName: { $0.lastPathComponent }
        )
        guard case let .ready(destinationRoot) = status else {
            XCTFail("expected ready, got \(status)")
            return
        }
        XCTAssertEqual(destinationRoot.standardizedFileURL.path, plan.destinationRoot.standardizedFileURL.path)
        XCTAssertEqual(destinationRoot.lastPathComponent, "Movies (2)")
    }

    func testPerformWritesOwnerMarkerOnceAndDoesNotOverwrite() throws {
        let chosen = try directory("Chosen")
        let scanned = try directory("Films")
        let owned = target(scanned, chosen, caseSensitive: true)
        let original = try file("clip.mkv", contents: "ORIGINAL", under: scanned)
        let temp = try file("temp.mkv", contents: "OPT", under: scratch)
        try move(
            original: original,
            temp: temp,
            chosen: chosen,
            relative: ["Films", "Nested"],
            fileName: "clip.mkv",
            owner: owned.ownerPath
        )

        let root = chosen.appendingPathComponent("Films", isDirectory: true)
        let nested = root.appendingPathComponent("Nested", isDirectory: true)
        XCTAssertEqual(try XCTUnwrap(ChosenFolderOwnerMarker.read(in: root)), owned.ownerPath)
        XCTAssertNil(ChosenFolderOwnerMarker.read(in: nested))
        XCTAssertNil(ChosenFolderOwnerMarker.read(in: chosen))

        let marker = root.appendingPathComponent(ChosenFolderOwnerMarker.fileName)
        try Data("preset-owner".utf8).write(to: marker)
        let second = try file("other.mkv", contents: "ORIGINAL2", under: scanned)
        let secondTemp = try file("temp2.mkv", contents: "OPT2", under: scratch)
        try move(
            original: second,
            temp: secondTemp,
            chosen: chosen,
            relative: ["Films", "Nested"],
            fileName: "other.mkv",
            owner: "should-not-replace"
        )
        XCTAssertEqual(try String(contentsOf: marker, encoding: .utf8), "preset-owner")
    }

    func testTwoSameNamedScannedFoldersDoNotMerge() throws {
        let chosen = try directory("Chosen")
        let scanA = try directory("a", "Movies")
        let scanB = try directory("b", "Movies")
        let originalA = try file("clip.mkv", contents: "ONE", under: scanA)
        let tempA = try file("temp-a.mkv", contents: "NEW-A", under: scratch)
        let originalB = try file("clip.mkv", contents: "TWO", under: scanB)
        let tempB = try file("temp-b.mkv", contents: "NEW-B", under: scratch)

        let targetA = target(scanA, chosen, caseSensitive: true)
        let planA = targetA.destinationPlan(volumeName: "DISK")
        XCTAssertEqual(planA.resolvedName, "Movies")
        XCTAssertFalse(planA.usesNumberedSibling)
        try move(
            original: originalA,
            temp: tempA,
            chosen: chosen,
            relative: [planA.resolvedName],
            fileName: "clip.mkv",
            owner: targetA.ownerPath
        )

        let targetB = target(scanB, chosen, caseSensitive: true)
        let planB = targetB.destinationPlan(volumeName: "DISK")
        XCTAssertEqual(planB.resolvedName, "Movies (2)")
        XCTAssertTrue(planB.usesNumberedSibling)
        try move(
            original: originalB,
            temp: tempB,
            chosen: chosen,
            relative: [planB.resolvedName],
            fileName: "clip.mkv",
            owner: targetB.ownerPath
        )

        XCTAssertEqual(try Data(contentsOf: chosen.appendingPathComponent("Movies/clip.mkv")), Data("ONE".utf8))
        XCTAssertEqual(try Data(contentsOf: chosen.appendingPathComponent("Movies (2)/clip.mkv")), Data("TWO".utf8))
        let firstNames = try FileManager.default.contentsOfDirectory(atPath: chosen.appendingPathComponent("Movies").path)
        let secondNames = try FileManager.default.contentsOfDirectory(atPath: chosen.appendingPathComponent("Movies (2)").path)
        XCTAssertEqual(Set(firstNames), Set(["clip.mkv", ChosenFolderOwnerMarker.fileName]))
        XCTAssertEqual(Set(secondNames), Set(["clip.mkv", ChosenFolderOwnerMarker.fileName]))
        XCTAssertEqual(
            try XCTUnwrap(ChosenFolderOwnerMarker.read(in: chosen.appendingPathComponent("Movies"))),
            targetA.ownerPath
        )
        XCTAssertEqual(
            try XCTUnwrap(ChosenFolderOwnerMarker.read(in: chosen.appendingPathComponent("Movies (2)"))),
            targetB.ownerPath
        )
    }

    func testOwnNumberedFolderIsReusedBeforeLowerFreeNumber() throws {
        let chosen = try directory("Chosen")
        let scanned = try directory("mine", "Movies")
        let owned = target(scanned, chosen, caseSensitive: true)
        try writeMarker("/owners/one", in: try directory("Movies", under: chosen))
        let sibling = try directory("Movies (3)", under: chosen)
        try writeMarker(owned.ownerPath, in: sibling)
        let plan = owned.destinationPlan(volumeName: "")
        XCTAssertEqual(plan.resolvedName, "Movies (3)")
        XCTAssertTrue(plan.usesNumberedSibling)
        XCTAssertEqual(plan.destinationRoot.standardizedFileURL.path, sibling.standardizedFileURL.path)
        XCTAssertTrue(plan.baseTakenByAnotherFolder)
        XCTAssertFalse(FileManager.default.fileExists(atPath: chosen.appendingPathComponent("Movies (2)").path))
    }

    func testUnmarkedBaseWithOwnNumberedFolderUsesOwnFolder() throws {
        let chosen = try directory("Chosen")
        let scanned = try directory("mine", "Movies")
        let owned = target(scanned, chosen, caseSensitive: true)
        _ = try directory("Movies", under: chosen)
        let sibling = try directory("Movies (2)", under: chosen)
        try writeMarker(owned.ownerPath, in: sibling)
        let plan = owned.destinationPlan(volumeName: "")
        XCTAssertEqual(plan.resolvedName, "Movies (2)")
        XCTAssertEqual(plan.destinationRoot.standardizedFileURL.path, sibling.standardizedFileURL.path)
        XCTAssertFalse(plan.baseTakenByAnotherFolder)
    }

    func testOtherMarkedBaseAndSecondGiveThird() throws {
        let chosen = try directory("Chosen")
        let scanned = try directory("mine", "Movies")
        try writeMarker("/owners/one", in: try directory("Movies", under: chosen))
        try writeMarker("/owners/two", in: try directory("Movies (2)", under: chosen))
        let plan = target(scanned, chosen, caseSensitive: true).destinationPlan(volumeName: "")
        XCTAssertEqual(plan.resolvedName, "Movies (3)")
        XCTAssertTrue(plan.usesNumberedSibling)
        XCTAssertTrue(plan.baseTakenByAnotherFolder)
        XCTAssertFalse(FileManager.default.fileExists(atPath: chosen.appendingPathComponent("Movies (3)").path))
    }

    private func target(_ scanned: URL, _ chosen: URL, caseSensitive: Bool) -> ChosenFolderTarget {
        ChosenFolderTarget(scannedRoot: scanned, chosenFolder: chosen, caseSensitive: caseSensitive)
    }

    private func directory(_ components: String..., under parent: URL? = nil) throws -> URL {
        var url = parent ?? scratch!
        for component in components {
            url = url.appendingPathComponent(component, isDirectory: true)
        }
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func file(_ name: String, contents: String, under parent: URL) throws -> URL {
        let url = parent.appendingPathComponent(name)
        try Data(contents.utf8).write(to: url)
        return url
    }

    private func writeMarker(_ owner: String, in directory: URL) throws {
        try Data(owner.utf8).write(to: directory.appendingPathComponent(ChosenFolderOwnerMarker.fileName))
    }

    private func flipLastComponentCase(_ path: String) -> String {
        let url = URL(fileURLWithPath: path)
        let name = url.lastPathComponent
        let flipped = name == name.lowercased() ? name.uppercased() : name.lowercased()
        return url.deletingLastPathComponent().appendingPathComponent(flipped).path
    }

    private func move(
        original: URL,
        temp: URL,
        chosen: URL,
        relative: [String],
        fileName: String,
        owner: String?
    ) throws {
        try ChosenFolderMove.perform(
            original: original,
            temp: temp,
            chosenFolder: chosen,
            relativeDirectory: relative,
            fileName: fileName,
            displayName: "Chosen",
            sameVolume: { _, _ in true },
            copyItem: { _, _ in
                throw TestMoveFailure()
            },
            moveItem: { source, destination in
                try FileManager.default.moveItem(at: source, to: destination)
            },
            replaceItem: { _, _ in
                throw TestMoveFailure()
            },
            owner: owner
        )
    }
}

private struct TestMoveFailure: Error {}
