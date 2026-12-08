import XCTest
@testable import RecastCore

final class RenameRuleTests: XCTestCase {
    func testStemFromSourceAndExtensionFromTarget() {
        XCTAssertEqual(RenameRule.newName(source: "Name.mkv", target: "file.mp4"), "Name.mp4")
        XCTAssertEqual(RenameRule.newName(source: "Name", target: "file.mp4"), "Name.mp4")
        XCTAssertEqual(RenameRule.newName(source: "Name.mkv", target: "a"), "Name")
        XCTAssertEqual(RenameRule.newName(source: "a.b.c.mkv", target: "x.y.mov"), "a.b.c.mov")
    }
}
