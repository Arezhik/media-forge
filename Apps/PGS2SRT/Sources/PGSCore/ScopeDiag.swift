import Foundation

/// Console lines for the review-window publishing warning (issue #36).
///
/// Cue text is not an input. Membership is cue ids only, so a line cannot carry
/// a subtitle. The app logs these with `os.Logger` in Debug builds.
public enum ScopeDiag {
    public static let subsystem = "com.pgs2srt.PGS2SRT"
    public static let category = "ScopeDiag"

    public enum TimeTrigger: String, Equatable, Sendable {
        case blur
        case returnKey = "return"
        case stepper
    }

    public enum FocusTarget: String, Equatable, Sendable {
        case text
        case time
    }

    public enum Event: Equatable, Sendable {
        case pickerOnChange(from: ReviewScope, to: ReviewScope, echo: Bool)
        case deferredSetScope(requested: ReviewScope, model: ReviewScope, echo: Bool)
        case keyboardScope(ReviewScope)
        case textDidEndEditing(cueID: UUID)
        case onEndCoalescing(cueID: UUID)
        case endCoalescingPublish(published: Bool, revision: Int)
        case timeCommit(field: DiagnosticTimeField, trigger: TimeTrigger, changed: Bool, cueID: UUID)
        case focus(target: FocusTarget, active: Bool, cueID: UUID?)
        case selection(count: Int, ids: [UUID])
        case dirty(Bool)
        case visibleRows(count: Int, ids: [UUID])
        /// The `window.isDocumentEdited` assignment in `updateNSView`.
        case documentEditedWrite(previous: Bool, requested: Bool, wrote: Bool)
    }

    public static func line(_ event: Event) -> String {
        switch event {
        case let .pickerOnChange(from, to, echo):
            return "picker-onchange from=\(from.rawValue) to=\(to.rawValue) echo=\(flag(echo))"
        case let .deferredSetScope(requested, model, echo):
            return "deferred-set-scope requested=\(requested.rawValue) model=\(model.rawValue) echo=\(flag(echo))"
        case let .keyboardScope(scope):
            return "keyboard-scope scope=\(scope.rawValue) shortcut=\(shortcut(scope))"
        case let .textDidEndEditing(cueID):
            return "text-did-end-editing cue=\(cueID.uuidString)"
        case let .onEndCoalescing(cueID):
            return "on-end-coalescing cue=\(cueID.uuidString)"
        case let .endCoalescingPublish(published, revision):
            return "end-coalescing-publish published=\(flag(published)) revision=\(revision)"
        case let .timeCommit(field, trigger, changed, cueID):
            return "time-commit field=\(field.rawValue) trigger=\(trigger.rawValue) changed=\(flag(changed)) cue=\(cueID.uuidString)"
        case let .focus(target, active, cueID):
            return "focus target=\(target.rawValue) active=\(flag(active)) cue=\(cue(cueID))"
        case let .selection(count, ids):
            return "selection count=\(count) ids=\(idList(ids))"
        case let .dirty(dirty):
            return "dirty dirty=\(flag(dirty))"
        case let .visibleRows(count, ids):
            return "visible-rows count=\(count) ids=\(idList(ids))"
        case let .documentEditedWrite(previous, requested, wrote):
            return "document-edited-write site=updateNSView previous=\(flag(previous)) requested=\(flag(requested)) wrote=\(flag(wrote))"
        }
    }

    private static func shortcut(_ scope: ReviewScope) -> String {
        switch scope {
        case .all: return "cmd-1"
        case .problems: return "cmd-2"
        case .edited: return "cmd-3"
        }
    }

    private static func flag(_ value: Bool) -> String {
        value ? "true" : "false"
    }

    private static func cue(_ id: UUID?) -> String {
        id?.uuidString ?? "none"
    }

    /// Sorted so the same membership always prints the same line.
    private static func idList(_ ids: [UUID]) -> String {
        let sorted = ids.map(\.uuidString).sorted()
        if sorted.isEmpty { return "none" }
        return sorted.joined(separator: ",")
    }
}
