import XCTest
@testable import RecastCore

final class RenamePlannerTests: XCTestCase {
    func testSourceNotAFolder() throws {
        let source = try fileURL("source.txt")
        let target = try TemporaryFolder.make()
        defer { TemporaryFolder.remove(source); TemporaryFolder.remove(target) }
        try TemporaryFolder.write("a.mp4", in: target, contents: "a")

        let result = RenamePlanner.plan(sourceFolder: source, targetFolder: target)
        guard case .failure(let error) = result else {
            return XCTFail("expected notAFolder, got \(result)")
        }
        XCTAssertEqual(error, .notAFolder([.source: source.path]))
    }

    func testTargetNotAFolder() throws {
        let source = try TemporaryFolder.make()
        let target = try fileURL("target.txt")
        defer { TemporaryFolder.remove(source); TemporaryFolder.remove(target) }
        try TemporaryFolder.write("a.mkv", in: source, contents: "a")

        let result = RenamePlanner.plan(sourceFolder: source, targetFolder: target)
        guard case .failure(let error) = result else {
            return XCTFail("expected notAFolder, got \(result)")
        }
        XCTAssertEqual(error, .notAFolder([.target: target.path]))
    }

    func testBothSidesNotAFolder() throws {
        let source = try fileURL("source.txt")
        let target = try fileURL("target.txt")
        defer { TemporaryFolder.remove(source); TemporaryFolder.remove(target) }

        let result = RenamePlanner.plan(sourceFolder: source, targetFolder: target)
        guard case .failure(let error) = result else {
            return XCTFail("expected notAFolder, got \(result)")
        }
        XCTAssertEqual(error, .notAFolder([.source: source.path, .target: target.path]))
    }

    func testSourceEmpty() throws {
        let source = try TemporaryFolder.make()
        let target = try TemporaryFolder.make()
        defer { TemporaryFolder.remove(source); TemporaryFolder.remove(target) }
        try TemporaryFolder.write(".hidden", in: source, contents: "skip")
        try TemporaryFolder.write("a.mp4", in: target, contents: "a")

        let result = RenamePlanner.plan(sourceFolder: source, targetFolder: target)
        guard case .failure(let error) = result else {
            return XCTFail("expected empty, got \(result)")
        }
        XCTAssertEqual(error, .empty([.source]))
    }

    func testTargetEmpty() throws {
        let source = try TemporaryFolder.make()
        let target = try TemporaryFolder.make()
        defer { TemporaryFolder.remove(source); TemporaryFolder.remove(target) }
        try TemporaryFolder.write("a.mkv", in: source, contents: "a")

        let result = RenamePlanner.plan(sourceFolder: source, targetFolder: target)
        guard case .failure(let error) = result else {
            return XCTFail("expected empty, got \(result)")
        }
        XCTAssertEqual(error, .empty([.target]))
    }

    func testBothEmpty() throws {
        let source = try TemporaryFolder.make()
        let target = try TemporaryFolder.make()
        defer { TemporaryFolder.remove(source); TemporaryFolder.remove(target) }

        let result = RenamePlanner.plan(sourceFolder: source, targetFolder: target)
        guard case .failure(let error) = result else {
            return XCTFail("expected empty, got \(result)")
        }
        XCTAssertEqual(error, .empty([.source, .target]))
    }

    func testCountMismatch() throws {
        let source = try TemporaryFolder.make()
        let target = try TemporaryFolder.make()
        defer { TemporaryFolder.remove(source); TemporaryFolder.remove(target) }
        try TemporaryFolder.write("a.mkv", in: source, contents: "a")
        try TemporaryFolder.write("b.mkv", in: source, contents: "b")
        try TemporaryFolder.write("only.mp4", in: target, contents: "t")

        let result = RenamePlanner.plan(sourceFolder: source, targetFolder: target)
        guard case .failure(let error) = result else {
            return XCTFail("expected countMismatch, got \(result)")
        }
        XCTAssertEqual(error, .countMismatch(source: 2, target: 1))
    }

    func testDuplicateNewName() throws {
        let plan = try pairedPlan(
            sources: ["Foo.avi": "s", "Foo.mkv": "s"],
            targets: ["a.mp4": "a", "b.mp4": "b"]
        )
        XCTAssertEqual(plan.rows.map(\.newName), ["Foo.mp4", "Foo.mp4"])
        XCTAssertEqual(plan.rows.map(\.clash), [.duplicateNewName, .duplicateNewName])
        XCTAssertEqual(plan.clashCount, 2)
    }

    func testDuplicateWithUnchangedRow() throws {
        let plan = try pairedPlan(
            sources: ["keep.a": "s", "keep.b": "s"],
            targets: ["keep.mp4": "stay", "video.mp4": "move"]
        )
        XCTAssertEqual(plan.rows[0].changes, false)
        XCTAssertNil(plan.rows[0].clash)
        XCTAssertEqual(plan.rows[1].currentName, "video.mp4")
        XCTAssertEqual(plan.rows[1].newName, "keep.mp4")
        XCTAssertEqual(plan.rows[1].clash, .duplicateNewName)
    }

    func testOverwriteHiddenFile() throws {
        let source = try TemporaryFolder.make()
        let target = try TemporaryFolder.make()
        defer { TemporaryFolder.remove(source); TemporaryFolder.remove(target) }
        try TemporaryFolder.write("clip.mkv", in: source, contents: "s")
        try TemporaryFolder.write("old.mp4", in: target, contents: "t")
        try TemporaryFolder.write(".secret", in: target, contents: "hidden")

        let listed = try FileManager.default.contentsOfDirectory(
            at: target,
            includingPropertiesForKeys: nil,
            options: []
        ).map(\.lastPathComponent)
        XCTAssertTrue(listed.contains(".secret"))

        let rows = [RenameRow(index: 0, currentName: "old.mp4", newName: ".secret")]
        let assigned = RenamePlanner.assignClashes(rows: rows, existingEntryNames: listed)
        XCTAssertEqual(assigned[0].clash, .overwritesExistingFile)

        let result = RenamePlanner.plan(sourceFolder: source, targetFolder: target)
        guard case .success(let plan) = result else {
            return XCTFail("hidden file must not change pairing, got \(result)")
        }
        XCTAssertEqual(plan.rows.count, 1)
        XCTAssertEqual(plan.rows[0].newName, "clip.mp4")
        XCTAssertNil(plan.rows[0].clash)
    }

    func testOverwriteSubfolder() throws {
        let source = try TemporaryFolder.make()
        let target = try TemporaryFolder.make()
        defer { TemporaryFolder.remove(source); TemporaryFolder.remove(target) }
        try TemporaryFolder.write("Movie.mkv", in: source, contents: "s")
        try TemporaryFolder.write("clip.mp4", in: target, contents: "t")
        try FileManager.default.createDirectory(
            at: target.appendingPathComponent("Movie.mp4", isDirectory: true),
            withIntermediateDirectories: true
        )

        let plan = try successPlan(source: source, target: target)
        XCTAssertEqual(plan.rows[0].newName, "Movie.mp4")
        XCTAssertEqual(plan.rows[0].clash, .overwritesExistingFile)
    }

    func testOverwriteCaseOnly() throws {
        let source = try TemporaryFolder.make()
        let target = try TemporaryFolder.make()
        defer { TemporaryFolder.remove(source); TemporaryFolder.remove(target) }
        try TemporaryFolder.write("Notes.mkv", in: source, contents: "s")
        try TemporaryFolder.write("video.mp4", in: target, contents: "t")
        try FileManager.default.createDirectory(
            at: target.appendingPathComponent("notes.mp4", isDirectory: true),
            withIntermediateDirectories: true
        )

        let plan = try successPlan(source: source, target: target)
        XCTAssertEqual(plan.rows[0].newName, "Notes.mp4")
        XCTAssertEqual(plan.rows[0].clash, .overwritesExistingFile)
    }

    func testCaseOnlyRenameIsNotAClash() throws {
        let plan = try pairedPlan(
            sources: ["file.srt": "s"],
            targets: ["File.mkv": "t"]
        )
        XCTAssertEqual(plan.rows[0].currentName, "File.mkv")
        XCTAssertEqual(plan.rows[0].newName, "file.mkv")
        XCTAssertTrue(plan.rows[0].changes)
        XCTAssertNil(plan.rows[0].clash)
        XCTAssertEqual(plan.clashCount, 0)
    }

    func testChainIsNotAClash() throws {
        let plan = try pairedPlan(
            sources: ["b.txt": "s", "c.txt": "s"],
            targets: ["a.mkv": "A", "b.mkv": "B"]
        )
        XCTAssertEqual(plan.rows.map(\.currentName), ["a.mkv", "b.mkv"])
        XCTAssertEqual(plan.rows.map(\.newName), ["b.mkv", "c.mkv"])
        XCTAssertEqual(plan.clashCount, 0)
        XCTAssertEqual(plan.changingCount, 2)
    }

    func testSwapIsNotAClash() {
        let rows = [
            RenameRow(index: 0, currentName: "a.txt", newName: "b.txt"),
            RenameRow(index: 1, currentName: "b.txt", newName: "a.txt"),
        ]
        let assigned = RenamePlanner.assignClashes(rows: rows, existingEntryNames: ["a.txt", "b.txt"])
        XCTAssertTrue(assigned.allSatisfy { $0.clash == nil })
    }

    private func fileURL(_ name: String) throws -> URL {
        let folder = try TemporaryFolder.make()
        try TemporaryFolder.write(name, in: folder, contents: "file")
        return folder.appendingPathComponent(name)
    }

    private func pairedPlan(sources: [String: String], targets: [String: String]) throws -> RenamePlan {
        let source = try TemporaryFolder.make()
        let target = try TemporaryFolder.make()
        addTeardownBlock {
            TemporaryFolder.remove(source)
            TemporaryFolder.remove(target)
        }
        for (name, contents) in sources {
            try TemporaryFolder.write(name, in: source, contents: contents)
        }
        for (name, contents) in targets {
            try TemporaryFolder.write(name, in: target, contents: contents)
        }
        return try successPlan(source: source, target: target)
    }

    private func successPlan(source: URL, target: URL) throws -> RenamePlan {
        let result = RenamePlanner.plan(sourceFolder: source, targetFolder: target)
        guard case .success(let plan) = result else {
            XCTFail("expected a plan, got \(result)")
            throw PlanError.empty([])
        }
        return plan
    }
}
