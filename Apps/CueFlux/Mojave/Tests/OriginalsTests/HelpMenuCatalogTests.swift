import XCTest
@testable import CueFluxMojaveCore

final class HelpMenuCatalogTests: XCTestCase {
    func testHelpMenuListsDebugExportThenLicenses() {
        XCTAssertEqual(HelpMenuCatalog.menuTitle, "Help")
        XCTAssertEqual(HelpMenuCatalog.itemTitles, ["Export Debug Log…", "Third-Party Licenses"])
    }

    func testIdentifiersAreDistinct() {
        XCTAssertNotEqual(HelpMenuCatalog.exportDebugLogID, HelpMenuCatalog.licensesID)
    }
}
