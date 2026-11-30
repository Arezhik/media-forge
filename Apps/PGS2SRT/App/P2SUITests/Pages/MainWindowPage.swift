import MediaTesting
import XCTest

// Page: the queue window. Drop screen when the list is empty, rows otherwise.
// Toolbar titles: Open…, Cancel All, Clear Finished. Conversion starts on drop.
// There is no separate Convert button and no tool-missing banner.
// `root` is `queueWindow` (`pgs2srt.queue`, then the drop screen or footer).
// Settings titles the selected pane, so a title filter is not enough.

/// The PGS2SRT queue window.
@MainActor
final class MainWindowPage: MediaTesting.MainWindowPage {
    override var root: XCUIElement { app.queueWindow }

    var banner: IntakeBannerComponent { IntakeBannerComponent(app: app) }
    var queue: QueueRowComponent { QueueRowComponent(app: app) }
    var footer: FooterSummaryComponent { FooterSummaryComponent(app: app) }

    func waitForDropScreen(timeout: TimeInterval = UITestTimeout.standard) {
        waitUntilLoaded(timeout: timeout)
        assertHintOnlyHeader(timeout: timeout)
        assertEmptyDrop(timeout: timeout)
        toolbarButton(prefix: "Open").requireExists(timeout: timeout, message: "The Open button never showed up")
        assertFooterOmitsExportDebugLog(timeout: timeout)
    }

    /// The app name is the window title. The content header is the hint line.
    func assertHintOnlyHeader(
        timeout: TimeInterval = UITestTimeout.standard,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let titled = UITestPoll.until(timeout) {
            self.root.title.contains("PGS2SRT")
        }
        XCTAssertTrue(titled, "The title bar should name PGS2SRT. It showed \(root.title)", file: file, line: line)
        let found = UITestPoll.until(timeout) { self.hintElement().exists }
        XCTAssertTrue(found, "The queue hint never showed up", file: file, line: line)
        XCTAssertTrue(
            hintElement().uiLabelAndValue.contains("Drop Blu-ray .sup files, .mkv files, or a folder. Each file becomes an .srt subtitle."),
            "The hint showed \(hintElement().uiLabelAndValue)",
            file: file,
            line: line
        )
    }

    /// `queueHint` may land on the text or on the group that holds it.
    private func hintElement() -> XCUIElement {
        let marked = [
            root.staticTexts["queueHint"],
            root.groups["queueHint"],
            root.otherElements["queueHint"],
        ]
        if let hit = marked.first(where: \.exists) {
            return hit
        }
        return root.staticTexts.matchingLabelOrValue(containing: "Drop Blu-ray .sup files").firstMatch
    }

    func assertEmptyDrop(
        timeout: TimeInterval = UITestTimeout.standard,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let found = UITestPoll.until(timeout) {
            self.root.groups["emptyDrop"].exists || self.root.otherElements["emptyDrop"].exists
        }
        XCTAssertTrue(found, "emptyDrop never showed up", file: file, line: line)
        requireText("Drop .sup or .mkv files, or a folder", timeout: timeout, file: file, line: line)
        requireText("You can also click Open…", timeout: timeout, file: file, line: line)
    }

    /// Export Debug Log stays in the Help menu. The footer does not show it.
    func assertFooterOmitsExportDebugLog(
        timeout: TimeInterval = UITestTimeout.standard,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        footer.requireSummary(containing: "pictures", timeout: timeout, file: file, line: line)
        let gone = UITestPoll.until(timeout) {
            !self.root.buttons["Export Debug Log"].exists
                && !self.root.buttons["Export Debug Log…"].exists
                && !self.root.staticTexts.matchingLabelOrValue(containing: "Export Debug Log").firstMatch.exists
        }
        XCTAssertFalse(root.buttons["Export Debug Log"].exists, "Export Debug Log was still in the window", file: file, line: line)
        XCTAssertFalse(root.buttons["Export Debug Log…"].exists, "Export Debug Log was still in the window", file: file, line: line)
        XCTAssertTrue(gone, "The footer still showed Export Debug Log", file: file, line: line)
    }

    /// Toolbar commands stay in the menu bar, including Help › Export Debug Log….
    func assertToolbarCommandsInMenus(file: StaticString = #filePath, line: UInt = #line) {
        requireMenuItem("Open…", in: "File", file: file, line: line)
        requireMenuItem("Cancel All", in: "File", file: file, line: line)
        requireMenuItem("Clear Finished", in: "File", file: file, line: line)
        requireMenuItem("Settings", in: "PGS2SRT", contains: true, file: file, line: line)
        requireMenuItem("Export Debug Log…", in: "Help", file: file, line: line)
    }

    private func requireMenuItem(
        _ title: String,
        in menuTitle: String,
        contains: Bool = false,
        file: StaticString,
        line: UInt
    ) {
        let menu = app.menuBars.firstMatch.menuBarItems[menuTitle]
        menu.clickWhenReady(message: "The \(menuTitle) menu never showed up", file: file, line: line)
        let format = contains
            ? "label CONTAINS %@ OR title CONTAINS %@"
            : "label == %@ OR title == %@"
        let item = menu.menuItems.matching(NSPredicate(format: format, title, title)).firstMatch
        item.requireExists(
            timeout: UITestTimeout.standard,
            message: "The \(menuTitle) menu never showed \(title)",
            file: file,
            line: line
        )
        app.typeKey(.escape, modifierFlags: [])
    }

    func requireText(
        _ text: String,
        timeout: TimeInterval = UITestTimeout.standard,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let exact = root.staticTexts.matchingLabelOrValue(equalTo: text).firstMatch
        let partial = root.staticTexts.matchingLabelOrValue(containing: text).firstMatch
        guard UITestWait.firstExisting([exact, partial], timeout: timeout) != nil else {
            XCTFail("Text '\(text)' never showed up", file: file, line: line)
            return
        }
    }

    func assertToolbar(_ title: String, enabled: Bool, file: StaticString = #filePath, line: UInt = #line) {
        let button = toolbarButton(exact: title)
        button.requireExists(timeout: UITestTimeout.standard, message: "The \(title) button never showed up", file: file, line: line)
        XCTAssertEqual(button.isEnabled, enabled, "\(title) enabled was \(button.isEnabled)", file: file, line: line)
    }

    func dismissBanner() {
        toolbarButton(exact: "Dismiss").clickWhenReady(message: "The Dismiss button never showed up")
    }

    func clickClearFinished() {
        toolbarButton(exact: "Clear Finished").clickWhenReady(message: "Clear Finished never showed up")
    }
}

@MainActor
extension XCUIApplication {
    /// Queue window while Settings may also be open.
    ///
    /// Identifier `pgs2srt.queue`, then the drop screen or the footer.
    /// The Settings title bar names the selected pane, so `mainWindow`'s title filter is not enough.
    var queueWindow: XCUIElement {
        let marked = windows["pgs2srt.queue"]
        if marked.exists { return marked }
        if let queue = windows.allElementsBoundByIndex.first(where: { window in
            window.staticTexts["settingsSummary"].exists
                || window.groups["emptyDrop"].exists
                || window.otherElements["emptyDrop"].exists
        }) {
            return queue
        }
        return mainWindow(identifier: "pgs2srt.queue")
    }
}
