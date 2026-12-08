import MediaTesting
import XCTest

// Paired fixture names show two preview rows and leave Rename enabled.

@MainActor
final class RecastSmokeUITests: BaseUITest {
    override func prepareFixtures() async throws {
        _ = try fixtures.createDummyFile(in: fixtures.input, named: "Name A.srt")
        _ = try fixtures.createDummyFile(in: fixtures.input, named: "Name B.srt")
        _ = try fixtures.createDummyFile(in: fixtures.output, named: "t00.mov")
        _ = try fixtures.createDummyFile(in: fixtures.output, named: "t01.mov")
    }

    func testPreviewShowsPairsAndRenameEnabled() {
        let page = MainWindowPage(app: app)
        page.waitForPreview()
        page.requireRowCount(2)
        page.requireRenameEnabled()
    }
}
