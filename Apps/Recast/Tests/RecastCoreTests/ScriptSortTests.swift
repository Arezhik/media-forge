import XCTest
@testable import RecastCore

final class ScriptSortTests: XCTestCase {
    func testPlainByteOrder() {
        let names = ["apple", "Episode 2", "Banana", "_under", "Episode 10", "Zed", "Episode 1"]
        XCTAssertEqual(
            ScriptSort.sorted(names),
            ["Banana", "Episode 1", "Episode 10", "Episode 2", "Zed", "_under", "apple"]
        )
    }
}
