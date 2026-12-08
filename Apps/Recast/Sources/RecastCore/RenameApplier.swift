import Foundation

public protocol FileOperations: Sendable {
    func moveItem(at: URL, to: URL) throws
    func fileExists(at: URL) -> Bool
}

public struct LocalFileOperations: FileOperations {
    public init() {}

    public func moveItem(at source: URL, to destination: URL) throws {
        try FileManager.default.moveItem(at: source, to: destination)
    }

    public func fileExists(at url: URL) -> Bool {
        FileManager.default.fileExists(atPath: url.path)
    }
}

public struct AppliedRenamePair: Equatable, Sendable {
    public let original: String
    public let new: String

    public init(original: String, new: String) {
        self.original = original
        self.new = new
    }
}

public struct AppliedRename: Equatable, Sendable {
    public let targetFolder: URL
    public let pairs: [AppliedRenamePair]

    public init(targetFolder: URL, pairs: [AppliedRenamePair]) {
        self.targetFolder = targetFolder
        self.pairs = pairs
    }
}

public enum RenameOutcome: Equatable, Sendable {
    case success(AppliedRename)
    case failed(message: String, restored: Int, total: Int, notRestored: [String])
}

public struct RenameApplier: Sendable {
    private let fileOperations: any FileOperations

    public init(fileOperations: any FileOperations = LocalFileOperations()) {
        self.fileOperations = fileOperations
    }

    /// Moves only changing rows. Refuses when the plan has clashes, or the disk now does.
    /// Phase 1 parks each file at `.recast-tmp-<UUID>-<index>`. Phase 2 moves those to the final names.
    /// Any error undoes completed moves in reverse (final, then temp, then original).
    public func apply(_ plan: RenamePlan) -> RenameOutcome {
        if plan.clashCount > 0 {
            return Self.refused("The plan has clashes and was not applied.")
        }

        let existingNames: [String]
        do {
            existingNames = try RenamePlanner.entryNames(in: plan.targetFolder)
        } catch {
            return Self.refused("Could not read the target folder: \(error)")
        }
        let rechecked = RenamePlanner.assignClashes(rows: plan.rows, existingEntryNames: existingNames)
        if rechecked.contains(where: { $0.clash != nil }) {
            return Self.refused("The target folder changed and the plan now has clashes.")
        }

        let changing = plan.rows.filter(\.changes).sorted { $0.index < $1.index }
        let batch = UUID().uuidString
        var completed: [CompletedMove] = []
        var displaced: [String] = []

        for row in changing {
            let source = plan.targetFolder.appendingPathComponent(row.currentName)
            let temp = plan.targetFolder.appendingPathComponent(".recast-tmp-\(batch)-\(row.index)")
            do {
                try fileOperations.moveItem(at: source, to: temp)
            } catch {
                return rollback(
                    completed: completed,
                    displaced: displaced,
                    message: "Could not move \(row.currentName): \(error)"
                )
            }
            completed.append(CompletedMove(from: source, to: temp, originalName: row.currentName))
            displaced.append(row.currentName)
        }

        for row in changing {
            let temp = plan.targetFolder.appendingPathComponent(".recast-tmp-\(batch)-\(row.index)")
            let final = plan.targetFolder.appendingPathComponent(row.newName)
            if fileOperations.fileExists(at: final) {
                return rollback(
                    completed: completed,
                    displaced: displaced,
                    message: "Destination already exists: \(row.newName)"
                )
            }
            do {
                try fileOperations.moveItem(at: temp, to: final)
            } catch {
                return rollback(
                    completed: completed,
                    displaced: displaced,
                    message: "Could not move \(row.currentName) to \(row.newName): \(error)"
                )
            }
            completed.append(CompletedMove(from: temp, to: final, originalName: row.currentName))
        }

        let pairs = changing.map { AppliedRenamePair(original: $0.currentName, new: $0.newName) }
        return .success(AppliedRename(targetFolder: plan.targetFolder, pairs: pairs))
    }

    /// Same two-phase move, with each applied pair reversed (new name back to original).
    public func undo(_ applied: AppliedRename) -> RenameOutcome {
        let rows = applied.pairs.enumerated().map { index, pair in
            RenameRow(index: index, currentName: pair.new, newName: pair.original)
        }
        return apply(RenamePlan(targetFolder: applied.targetFolder, rows: rows))
    }

    private static func refused(_ message: String) -> RenameOutcome {
        .failed(message: message, restored: 0, total: 0, notRestored: [])
    }

    private func rollback(completed: [CompletedMove], displaced: [String], message: String) -> RenameOutcome {
        var blocked = Set<String>()
        for move in completed.reversed() {
            if blocked.contains(move.originalName) { continue }
            do {
                try fileOperations.moveItem(at: move.to, to: move.from)
            } catch {
                blocked.insert(move.originalName)
            }
        }
        let notRestored = displaced.filter { blocked.contains($0) }
        return .failed(
            message: message,
            restored: displaced.count - notRestored.count,
            total: displaced.count,
            notRestored: notRestored
        )
    }
}

private struct CompletedMove: Sendable {
    let from: URL
    let to: URL
    let originalName: String
}
