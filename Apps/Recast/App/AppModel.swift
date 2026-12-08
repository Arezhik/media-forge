import Foundation
import Observation
import RecastCore
import MediaUI

/// Window state for Recast. Folder changes clear the banner and rebuild the preview.
/// Sorting the table changes display order only; `plan.rows` keeps the pairing.
@MainActor
@Observable
final class AppModel {
    enum Banner: Equatable {
        case notAFolder(sourcePath: String?, targetPath: String?)
        case empty(source: Bool, target: Bool, sourceName: String, targetName: String)
        case countMismatch(source: Int, target: Int)
        case clashes(Int)
        case success(AppliedRename)
        case failure(message: String, restored: Int, total: Int, lines: [String])
        case undone(restored: Int, total: Int, skipped: [String])
    }

    var sourceURL: URL?
    var targetURL: URL?
    var plan: RenamePlan?
    var banner: Banner?
    var isRenaming = false
    /// Empty keeps the planner order. A comparator reorders a display copy only.
    var sortOrder: [KeyPathComparator<RenameRow>] = []
    var confirmPresented = false
    var selection = Set<RenameRow.ID>()
    private(set) var canUndoRename = false
    private(set) var canRedoRename = false

    private var lastApplied: AppliedRename?
    private var undoManager: UndoManager?
    private var handlingUndoManager = false

    init() {
        applyUITestingPresets()
    }

    var displayedRows: [RenameRow] {
        guard let rows = plan?.rows else { return [] }
        guard !sortOrder.isEmpty else { return rows }
        return rows.sorted(using: sortOrder)
    }

    var showsTableError: Bool {
        switch banner {
        case .notAFolder, .empty, .countMismatch:
            return true
        default:
            return false
        }
    }

    var showsPlaceholder: Bool {
        plan == nil && !showsTableError
    }

    var showsRows: Bool {
        plan != nil && !showsTableError
    }

    var canRename: Bool {
        guard sourceURL != nil, targetURL != nil, !isRenaming, let plan else { return false }
        if showsTableError { return false }
        if plan.clashCount > 0 { return false }
        if case .success = banner { return false }
        if plan.changingCount == 0 { return false }
        return true
    }

    var canRescan: Bool {
        sourceURL != nil || targetURL != nil
    }

    /// Spoken when Rename… is disabled. Nil while a rename is running or the button is enabled.
    var renameDisabledReason: String? {
        if isRenaming { return nil }
        if sourceURL == nil || targetURL == nil { return "Choose both folders first" }
        if showsTableError { return "Fix the error first" }
        if (plan?.clashCount ?? 0) > 0 { return "Fix the name clashes first" }
        if case .success = banner { return "Already renamed" }
        if plan?.changingCount == 0 { return "Already renamed" }
        return nil
    }

    var confirmTitle: String {
        let count = plan?.changingCount ?? 0
        let folder = targetURL?.lastPathComponent ?? ""
        if count == 1 {
            return "Rename 1 file in \(folder)?"
        }
        return "Rename \(count) files in \(folder)?"
    }

    var currentNameSortAnnouncement: String {
        guard let comparator = sortOrder.first else { return "not sorted" }
        switch comparator.order {
        case .forward:
            return "sorted ascending"
        case .reverse:
            return "sorted descending"
        }
    }

    func attachUndoManager(_ manager: UndoManager?) {
        guard undoManager !== manager else { return }
        undoManager = manager
        guard let manager, let lastApplied, canUndoRename, !manager.canUndo else { return }
        registerUndo(applied: lastApplied)
    }

    func chooseSource() {
        guard !isRenaming else { return }
        guard let url = FilePanels.chooseFolder(
            title: "Choose Source Folder",
            prompt: "Choose",
            directoryURL: sourceURL
        ) else { return }
        sourceURL = url
        folderChanged()
    }

    func chooseTarget() {
        guard !isRenaming else { return }
        guard let url = FilePanels.chooseFolder(
            title: "Choose Target Folder",
            prompt: "Choose",
            directoryURL: targetURL
        ) else { return }
        targetURL = url
        folderChanged()
    }

    func rescan() {
        banner = nil
        rebuildPlan()
    }

    func requestRename() {
        guard canRename else { return }
        confirmPresented = true
    }

    /// Rechecks the folders, then applies off the main actor. A changed plan closes the sheet and shows that state instead.
    func rename() {
        guard canRename, let sourceURL, let targetURL, let plan else { return }
        confirmPresented = false
        isRenaming = true
        let expected = plan
        Task {
            let attempt = await Task.detached(priority: .userInitiated) {
                RenameWork.attempt(source: sourceURL, target: targetURL, expected: expected)
            }.value
            isRenaming = false
            apply(attempt)
        }
    }

    func undo() {
        guard canUndoRename, !isRenaming else { return }
        if let undoManager, undoManager.canUndo, !handlingUndoManager {
            undoManager.undo()
            return
        }
        guard let lastApplied else { return }
        performUndo(lastApplied)
    }

    func redo() {
        guard canRedoRename, !isRenaming else { return }
        if let undoManager, undoManager.canRedo, !handlingUndoManager {
            undoManager.redo()
            return
        }
    }

    private func folderChanged() {
        banner = nil
        dropUndo()
        rescan()
    }

    private func dropUndo() {
        lastApplied = nil
        canUndoRename = false
        canRedoRename = false
        undoManager?.removeAllActions()
    }

    private func rebuildPlan() {
        guard let sourceURL, let targetURL else {
            plan = nil
            return
        }
        switch RenamePlanner.plan(sourceFolder: sourceURL, targetFolder: targetURL) {
        case .success(let plan):
            self.plan = plan
            selection = []
            if plan.clashCount > 0 {
                banner = .clashes(plan.clashCount)
            }
        case .failure(let error):
            plan = nil
            selection = []
            banner = banner(for: error)
        }
    }

    private func apply(_ attempt: RenameAttempt) {
        switch attempt {
        case .blocked(let error):
            plan = nil
            selection = []
            banner = banner(for: error)
        case .replaced(let plan):
            self.plan = plan
            selection = []
            banner = plan.clashCount > 0 ? .clashes(plan.clashCount) : nil
        case .applied(.success(let applied)):
            banner = .success(applied)
            lastApplied = applied
            canUndoRename = true
            canRedoRename = false
            registerUndo(applied: applied)
        case .applied(.failed(let message, let restored, let total, let notRestored)):
            banner = failureBanner(
                message: message,
                restored: restored,
                total: total,
                notRestored: notRestored
            )
        }
    }

    private func performUndo(_ applied: AppliedRename) {
        handlingUndoManager = true
        undoManager?.registerUndo(withTarget: self) { model in
            MainActor.assumeIsolated {
                model.performRedo(applied)
            }
        }
        undoManager?.setActionName("Rename")
        handlingUndoManager = false
        isRenaming = true
        Task {
            let outcome = await Task.detached(priority: .userInitiated) {
                RenameApplier().undo(applied)
            }.value
            isRenaming = false
            finishUndo(outcome, applied: applied)
        }
    }

    private func performRedo(_ applied: AppliedRename) {
        handlingUndoManager = true
        undoManager?.registerUndo(withTarget: self) { model in
            MainActor.assumeIsolated {
                model.performUndo(applied)
            }
        }
        undoManager?.setActionName("Rename")
        handlingUndoManager = false
        isRenaming = true
        let forward = RenamePlan(
            targetFolder: applied.targetFolder,
            rows: applied.pairs.enumerated().map { index, pair in
                RenameRow(index: index, currentName: pair.original, newName: pair.new)
            }
        )
        Task {
            let outcome = await Task.detached(priority: .userInitiated) {
                RenameApplier().apply(forward)
            }.value
            isRenaming = false
            switch outcome {
            case .success(let appliedAgain):
                banner = .success(appliedAgain)
                lastApplied = appliedAgain
                canUndoRename = true
                canRedoRename = false
                rescanKeepingSuccess()
            case .failed(let message, let restored, let total, let notRestored):
                banner = failureBanner(
                    message: message,
                    restored: restored,
                    total: total,
                    notRestored: notRestored
                )
                canUndoRename = false
                canRedoRename = false
            }
        }
    }

    /// Keeps the pre-rename rows on screen after success. A rescan would show the names already applied.
    private func rescanKeepingSuccess() {
        guard case .success(let applied) = banner else { return }
        banner = .success(applied)
    }

    private func finishUndo(_ outcome: RenameOutcome, applied: AppliedRename) {
        let restored: Int
        let total: Int
        let skipped: [String]
        switch outcome {
        case .success(let reversed):
            restored = reversed.pairs.count
            total = applied.pairs.count
            skipped = []
            lastApplied = nil
            canUndoRename = false
            canRedoRename = true
        case .failed(_, let putBack, let attempted, let notRestored):
            restored = putBack
            total = max(attempted, applied.pairs.count)
            skipped = notRestored
            lastApplied = nil
            canUndoRename = false
            canRedoRename = restored > 0
        }
        let previous = banner
        banner = nil
        rebuildPlan()
        if showsTableError {
            return
        }
        if case .clashes = banner {
            return
        }
        banner = .undone(restored: restored, total: total, skipped: skipped)
        if previous != nil || plan != nil {
            selection = Set(plan?.rows.map(\.id) ?? [])
        }
    }

    private func registerUndo(applied: AppliedRename) {
        guard let undoManager else { return }
        handlingUndoManager = true
        undoManager.registerUndo(withTarget: self) { model in
            MainActor.assumeIsolated {
                model.performUndo(applied)
            }
        }
        undoManager.setActionName("Rename")
        handlingUndoManager = false
    }

    private func failureBanner(
        message: String,
        restored: Int,
        total: Int,
        notRestored: [String]
    ) -> Banner {
        let lines = notRestored.map { name -> String in
            if let row = plan?.rows.first(where: { $0.currentName == name }) {
                return "“\(name)” is now “\(row.newName)”."
            }
            return "“\(name)”."
        }
        return .failure(message: message, restored: restored, total: total, lines: lines)
    }

    private func banner(for error: PlanError) -> Banner {
        switch error {
        case .notAFolder(let sides):
            return .notAFolder(sourcePath: sides[.source], targetPath: sides[.target])
        case .empty(let sides):
            return .empty(
                source: sides.contains(.source),
                target: sides.contains(.target),
                sourceName: sourceURL?.lastPathComponent ?? "Source Names",
                targetName: targetURL?.lastPathComponent ?? "Target Files"
            )
        case .countMismatch(let source, let target):
            return .countMismatch(source: source, target: target)
        }
    }

    private func applyUITestingPresets() {
        guard UITestingLaunch.isActive else { return }
        if let source = UITestingLaunch.sourceFolder {
            sourceURL = source
        }
        if let target = UITestingLaunch.targetFolder {
            targetURL = target
        }
        if sourceURL != nil || targetURL != nil {
            rescan()
        }
    }
}

extension RenameRow: Identifiable {
    public var id: Int { index }
}

private enum RenameAttempt: Sendable {
    case applied(RenameOutcome)
    case blocked(PlanError)
    case replaced(RenamePlan)
}

private enum RenameWork {
    static func attempt(source: URL, target: URL, expected: RenamePlan) -> RenameAttempt {
        switch RenamePlanner.plan(sourceFolder: source, targetFolder: target) {
        case .failure(let error):
            return .blocked(error)
        case .success(let fresh):
            if fresh != expected {
                return .replaced(fresh)
            }
            return .applied(RenameApplier().apply(fresh))
        }
    }
}

extension AppModel.Banner {
    var title: String {
        switch self {
        case .notAFolder(let sourcePath, let targetPath):
            var lines: [String] = []
            if sourcePath != nil {
                lines.append("The Source Names folder can’t be found.")
            }
            if targetPath != nil {
                lines.append("The Target Files folder can’t be found.")
            }
            return lines.joined(separator: "\n")
        case .empty(let source, let target, _, _):
            if source && target {
                return "Both folders are empty."
            }
            if source {
                return "The Source Names folder is empty."
            }
            return "The Target Files folder is empty."
        case .countMismatch:
            return "File count mismatch."
        case .clashes(let count):
            return count == 1 ? "1 name clash." : "\(count) name clashes."
        case .success(let applied):
            let count = applied.pairs.count
            return count == 1 ? "Renamed 1 file" : "Renamed \(count) files"
        case .failure(_, let restored, let total, let lines):
            if total == 0 {
                return "Couldn’t rename the files."
            }
            if lines.isEmpty {
                return "Couldn’t rename the files. All \(total) files were put back to their original names."
            }
            return "Couldn’t rename the files. \(restored) of \(total) files were put back."
        case .undone(let restored, let total, let skipped):
            if skipped.isEmpty {
                return "Rename undone. \(total) files have their original names again."
            }
            return "Rename undone. \(restored) of \(total) files have their original names again."
        }
    }

    var detail: String? {
        switch self {
        case .notAFolder(let sourcePath, let targetPath):
            var lines: [String] = []
            if let sourcePath {
                lines.append("“\(sourcePath)” isn’t a folder or isn’t available.")
            }
            if let targetPath {
                lines.append("“\(targetPath)” isn’t a folder or isn’t available.")
            }
            return lines.isEmpty ? nil : lines.joined(separator: "\n")
        case .empty(let source, let target, let sourceName, let targetName):
            if source && target { return nil }
            if source { return "No files found in “\(sourceName)”." }
            if target { return "No files found in “\(targetName)”." }
            return nil
        case .countMismatch(let source, let target):
            return "Source Names has \(source) files; Target Files has \(target) files. The counts must match to pair them."
        case .clashes:
            return "Rename… stays off until a Rescan comes back clean."
        case .success:
            return nil
        case .failure(let message, _, _, let lines):
            let parts = [message.isEmpty ? nil : message, lines.isEmpty ? nil : lines.joined(separator: " ")]
            let text = parts.compactMap { $0 }.joined(separator: " ")
            return text.isEmpty ? nil : text
        case .undone(_, _, let skipped):
            guard !skipped.isEmpty else { return nil }
            return skipped.map { "“\($0)”." }.joined(separator: " ")
        }
    }

    var accessibilityID: String {
        switch self {
        case .notAFolder, .empty, .countMismatch:
            return "recast.banner.error"
        case .clashes:
            return "recast.banner.clash"
        case .success:
            return "recast.banner.success"
        case .failure:
            return "recast.banner.failure"
        case .undone:
            return "recast.banner.undone"
        }
    }

    var accessibilityText: String {
        switch self {
        case .notAFolder, .empty, .countMismatch, .clashes, .failure:
            let body = [title, detail].compactMap { $0 }.joined(separator: " ")
            return "Error. \(body)"
        case .success, .undone:
            return [title, detail].compactMap { $0 }.joined(separator: " ")
        }
    }

    var showsRescan: Bool {
        switch self {
        case .notAFolder, .empty, .countMismatch, .clashes, .failure:
            return true
        case .success, .undone:
            return false
        }
    }

    var showsUndo: Bool {
        if case .success = self { return true }
        return false
    }

    var glyph: String {
        switch self {
        case .notAFolder, .empty, .countMismatch, .failure:
            return "xmark.octagon.fill"
        case .clashes:
            return "exclamationmark.triangle.fill"
        case .success:
            return "checkmark.circle.fill"
        case .undone:
            return "arrow.uturn.backward.circle.fill"
        }
    }

    var isGreen: Bool {
        switch self {
        case .success, .undone:
            return true
        default:
            return false
        }
    }
}
