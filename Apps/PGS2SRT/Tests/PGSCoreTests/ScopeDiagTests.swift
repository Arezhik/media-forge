import XCTest
@testable import PGSCore

final class ScopeDiagTests: XCTestCase {
    private let first = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
    private let second = UUID(uuidString: "00000000-0000-0000-0000-000000000002")!

    func testScopeLinesNameTheControlAndNotCueText() {
        XCTAssertEqual(ScopeDiag.subsystem, "com.pgs2srt.PGS2SRT")
        XCTAssertEqual(ScopeDiag.category, "ScopeDiag")
        XCTAssertEqual(
            ScopeDiag.line(.pickerOnChange(from: .all, to: .problems, echo: false)),
            "picker-onchange from=all to=problems echo=false"
        )
        XCTAssertEqual(
            ScopeDiag.line(.deferredSetScope(requested: .edited, model: .all, echo: true)),
            "deferred-set-scope requested=edited model=all echo=true"
        )
        XCTAssertEqual(
            ScopeDiag.line(.keyboardScope(.problems)),
            "keyboard-scope scope=problems shortcut=cmd-2"
        )
        XCTAssertEqual(ScopeDiag.line(.keyboardScope(.all)), "keyboard-scope scope=all shortcut=cmd-1")
        XCTAssertEqual(ScopeDiag.line(.keyboardScope(.edited)), "keyboard-scope scope=edited shortcut=cmd-3")
    }

    func testEditCommitLinesUseIdsOnly() {
        XCTAssertEqual(
            ScopeDiag.line(.textDidEndEditing(cueID: first)),
            "text-did-end-editing cue=00000000-0000-0000-0000-000000000001"
        )
        XCTAssertEqual(
            ScopeDiag.line(.onEndCoalescing(cueID: first)),
            "on-end-coalescing cue=00000000-0000-0000-0000-000000000001"
        )
        XCTAssertEqual(
            ScopeDiag.line(.endCoalescingPublish(published: true, revision: 4)),
            "end-coalescing-publish published=true revision=4"
        )
        XCTAssertEqual(
            ScopeDiag.line(.timeCommit(field: .start, trigger: .blur, changed: true, cueID: second)),
            "time-commit field=start trigger=blur changed=true cue=00000000-0000-0000-0000-000000000002"
        )
        XCTAssertEqual(
            ScopeDiag.line(.timeCommit(field: .end, trigger: .returnKey, changed: false, cueID: second)),
            "time-commit field=end trigger=return changed=false cue=00000000-0000-0000-0000-000000000002"
        )
        XCTAssertEqual(
            ScopeDiag.line(.focus(target: .text, active: false, cueID: first)),
            "focus target=text active=false cue=00000000-0000-0000-0000-000000000001"
        )
        XCTAssertEqual(
            ScopeDiag.line(.focus(target: .time, active: true, cueID: nil)),
            "focus target=time active=true cue=none"
        )
        XCTAssertEqual(ScopeDiag.line(.dirty(true)), "dirty dirty=true")
        XCTAssertEqual(
            ScopeDiag.line(.documentEditedWrite(previous: false, requested: true, wrote: true)),
            "document-edited-write site=updateNSView previous=false requested=true wrote=true"
        )
    }

    func testVisibleMembershipSortsIdsAndOmitsText() {
        let line = ScopeDiag.line(.visibleRows(count: 2, ids: [second, first]))
        XCTAssertEqual(
            line,
            "visible-rows count=2 ids=00000000-0000-0000-0000-000000000001,00000000-0000-0000-0000-000000000002"
        )
        XCTAssertEqual(ScopeDiag.line(.selection(count: 0, ids: [])), "selection count=0 ids=none")
        let spilled = "Hello from the picture"
        XCTAssertFalse(line.contains(spilled))
        XCTAssertFalse(ScopeDiag.line(.selection(count: 1, ids: [first])).contains(spilled))
    }
}
