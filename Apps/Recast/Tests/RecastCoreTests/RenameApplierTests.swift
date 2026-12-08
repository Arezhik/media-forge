import XCTest
@testable import RecastCore

final class RenameApplierTests: XCTestCase {
    func testPlainApplyAndUndoRestores() throws {
        let source = try TemporaryFolder.make()
        let target = try TemporaryFolder.make()
        defer { TemporaryFolder.remove(source); TemporaryFolder.remove(target) }
        try TemporaryFolder.write("Name.mkv", in: source, contents: "stem")
        try TemporaryFolder.write("file.mp4", in: target, contents: "payload")

        let plan = try expectPlan(source: source, target: target)
        let applier = RenameApplier()
        guard case .success(let applied) = applier.apply(plan) else {
            return XCTFail("apply failed")
        }
        XCTAssertEqual(applied.pairs, [AppliedRenamePair(original: "file.mp4", new: "Name.mp4")])
        XCTAssertEqual(try TemporaryFolder.read("Name.mp4", in: target), "payload")
        XCTAssertFalse(TemporaryFolder.exists("file.mp4", in: target))
        XCTAssertEqual(try TemporaryFolder.read("Name.mkv", in: source), "stem")

        guard case .success = applier.undo(applied) else {
            return XCTFail("undo failed")
        }
        XCTAssertEqual(try TemporaryFolder.read("file.mp4", in: target), "payload")
        XCTAssertFalse(TemporaryFolder.exists("Name.mp4", in: target))
    }

    func testChainKeepsBytes() throws {
        let source = try TemporaryFolder.make()
        let target = try TemporaryFolder.make()
        defer { TemporaryFolder.remove(source); TemporaryFolder.remove(target) }
        try TemporaryFolder.write("b.txt", in: source, contents: "s")
        try TemporaryFolder.write("c.txt", in: source, contents: "s")
        try TemporaryFolder.write("a.mkv", in: target, contents: "A")
        try TemporaryFolder.write("b.mkv", in: target, contents: "B")

        let plan = try expectPlan(source: source, target: target)
        XCTAssertEqual(plan.clashCount, 0)
        guard case .success(let applied) = RenameApplier().apply(plan) else {
            return XCTFail("chain apply failed")
        }
        XCTAssertEqual(try TemporaryFolder.read("b.mkv", in: target), "A")
        XCTAssertEqual(try TemporaryFolder.read("c.mkv", in: target), "B")
        XCTAssertFalse(TemporaryFolder.exists("a.mkv", in: target))

        guard case .success = RenameApplier().undo(applied) else {
            return XCTFail("chain undo failed")
        }
        XCTAssertEqual(try TemporaryFolder.read("a.mkv", in: target), "A")
        XCTAssertEqual(try TemporaryFolder.read("b.mkv", in: target), "B")
        XCTAssertFalse(TemporaryFolder.exists("c.mkv", in: target))
    }

    func testSwapKeepsBytes() throws {
        let target = try TemporaryFolder.make()
        defer { TemporaryFolder.remove(target) }
        try TemporaryFolder.write("a.txt", in: target, contents: "A")
        try TemporaryFolder.write("b.txt", in: target, contents: "B")
        let plan = RenamePlan(targetFolder: target, rows: [
            RenameRow(index: 0, currentName: "a.txt", newName: "b.txt"),
            RenameRow(index: 1, currentName: "b.txt", newName: "a.txt"),
        ])
        guard case .success(let applied) = RenameApplier().apply(plan) else {
            return XCTFail("swap apply failed")
        }
        XCTAssertEqual(try TemporaryFolder.read("a.txt", in: target), "B")
        XCTAssertEqual(try TemporaryFolder.read("b.txt", in: target), "A")

        guard case .success = RenameApplier().undo(applied) else {
            return XCTFail("swap undo failed")
        }
        XCTAssertEqual(try TemporaryFolder.read("a.txt", in: target), "A")
        XCTAssertEqual(try TemporaryFolder.read("b.txt", in: target), "B")
    }

    func testCaseOnlyRename() throws {
        let source = try TemporaryFolder.make()
        let target = try TemporaryFolder.make()
        defer { TemporaryFolder.remove(source); TemporaryFolder.remove(target) }
        try TemporaryFolder.write("file.srt", in: source, contents: "s")
        try TemporaryFolder.write("File.mkv", in: target, contents: "Z")

        let plan = try expectPlan(source: source, target: target)
        XCTAssertEqual(plan.clashCount, 0)
        guard case .success(let applied) = RenameApplier().apply(plan) else {
            return XCTFail("case-only apply failed")
        }
        XCTAssertEqual(try TemporaryFolder.read("file.mkv", in: target), "Z")
        XCTAssertEqual(try TemporaryFolder.names(in: target), ["file.mkv"])

        guard case .success = RenameApplier().undo(applied) else {
            return XCTFail("case-only undo failed")
        }
        XCTAssertEqual(try TemporaryFolder.read("File.mkv", in: target), "Z")
        XCTAssertEqual(try TemporaryFolder.names(in: target), ["File.mkv"])
    }

    func testRefusesClashWithoutTouchingFiles() throws {
        let source = try TemporaryFolder.make()
        let target = try TemporaryFolder.make()
        defer { TemporaryFolder.remove(source); TemporaryFolder.remove(target) }
        try TemporaryFolder.write("Foo.avi", in: source, contents: "s")
        try TemporaryFolder.write("Foo.mkv", in: source, contents: "s")
        try TemporaryFolder.write("a.mp4", in: target, contents: "A")
        try TemporaryFolder.write("b.mp4", in: target, contents: "B")
        let plan = try expectPlan(source: source, target: target)
        XCTAssertGreaterThan(plan.clashCount, 0)

        let operations = CountingFileOperations()
        guard case .failed(let message, let restored, let total, let notRestored) = RenameApplier(fileOperations: operations).apply(plan) else {
            return XCTFail("expected refusal")
        }
        XCTAssertTrue(message.contains("clash"))
        XCTAssertEqual(restored, 0)
        XCTAssertEqual(total, 0)
        XCTAssertEqual(notRestored, [])
        XCTAssertEqual(operations.moves, 0)
        XCTAssertEqual(try TemporaryFolder.read("a.mp4", in: target), "A")
        XCTAssertEqual(try TemporaryFolder.read("b.mp4", in: target), "B")
    }

    func testFailureRollsBackEveryMove() throws {
        let target = try stagedPair()
        defer { TemporaryFolder.remove(target) }
        let plan = renameBoth(in: target)
        // Phase 1 is moves 1 and 2. Move 3 is the first phase-2 rename.
        let operations = FailingFileOperations(failingAttempts: [3])
        guard case .failed(_, let restored, let total, let notRestored) = RenameApplier(fileOperations: operations).apply(plan) else {
            return XCTFail("expected failure")
        }
        XCTAssertEqual(restored, total)
        XCTAssertEqual(total, 2)
        XCTAssertEqual(notRestored, [])
        XCTAssertEqual(try TemporaryFolder.read("old-a.txt", in: target), "A")
        XCTAssertEqual(try TemporaryFolder.read("old-b.txt", in: target), "B")
        XCTAssertFalse(TemporaryFolder.exists("new-a.txt", in: target))
        XCTAssertFalse(TemporaryFolder.exists("new-b.txt", in: target))
    }

    func testPartialRollbackReportsName() throws {
        let target = try stagedPair()
        defer { TemporaryFolder.remove(target) }
        let plan = renameBoth(in: target)
        // Move 3 fails the first phase-2 rename. Move 4 is the first undo (old-b back from its temp).
        let operations = FailingFileOperations(failingAttempts: [3, 4])
        guard case .failed(_, let restored, let total, let notRestored) = RenameApplier(fileOperations: operations).apply(plan) else {
            return XCTFail("expected failure")
        }
        XCTAssertEqual(total, 2)
        XCTAssertEqual(restored, 1)
        XCTAssertEqual(notRestored, ["old-b.txt"])
        XCTAssertEqual(try TemporaryFolder.read("old-a.txt", in: target), "A")
        XCTAssertFalse(TemporaryFolder.exists("old-b.txt", in: target))
    }

    private func stagedPair() throws -> URL {
        let target = try TemporaryFolder.make()
        try TemporaryFolder.write("old-a.txt", in: target, contents: "A")
        try TemporaryFolder.write("old-b.txt", in: target, contents: "B")
        return target
    }

    private func renameBoth(in target: URL) -> RenamePlan {
        RenamePlan(targetFolder: target, rows: [
            RenameRow(index: 0, currentName: "old-a.txt", newName: "new-a.txt"),
            RenameRow(index: 1, currentName: "old-b.txt", newName: "new-b.txt"),
        ])
    }

    private func expectPlan(source: URL, target: URL) throws -> RenamePlan {
        let result = RenamePlanner.plan(sourceFolder: source, targetFolder: target)
        guard case .success(let plan) = result else {
            XCTFail("expected a plan, got \(result)")
            throw PlanError.empty([])
        }
        return plan
    }
}

private final class CountingFileOperations: FileOperations, @unchecked Sendable {
    private(set) var moves = 0

    func moveItem(at source: URL, to destination: URL) throws {
        moves += 1
        try FileManager.default.moveItem(at: source, to: destination)
    }

    func fileExists(at url: URL) -> Bool {
        FileManager.default.fileExists(atPath: url.path)
    }
}

private final class FailingFileOperations: FileOperations, @unchecked Sendable {
    private var attempts = 0
    private let failingAttempts: Set<Int>

    init(failingAttempts: Set<Int>) {
        self.failingAttempts = failingAttempts
    }

    func moveItem(at source: URL, to destination: URL) throws {
        attempts += 1
        if failingAttempts.contains(attempts) {
            throw CocoaError(.fileWriteUnknown)
        }
        try FileManager.default.moveItem(at: source, to: destination)
    }

    func fileExists(at url: URL) -> Bool {
        FileManager.default.fileExists(atPath: url.path)
    }
}
