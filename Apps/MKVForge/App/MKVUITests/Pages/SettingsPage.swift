import MediaTesting
import XCTest

// Page: the Settings window (`SettingsView`). A page owns locators and actions.
//
// Opening Settings is the application menu item "Settings…" (SwiftUI `Settings` scene, also ⌘,).
// The navigation title is "MKVForge Settings". The pane has an MKVToolNix section and
// "When a batch finishes" toggles ("Send a notification", "Bounce the Dock icon"),
// the Scanning switch "Scan child folders" (off by default), the Cancel switch
// "Cancel stops the current file immediately" (off by default), and the Experimental
// switch "Two files at a time" (off by default, identifier `twoFilesAtATime`).
//
// Do not use `app.windows["MKVForge Settings"]` as the only lookup. The window title
// may be "Settings" or empty, with the navigation title as a static text.
// Controls are this window's `switches`, `checkBoxes`, `buttons`, and `staticTexts`.
// Do not query `app.descendants`. That snapshot includes the main window and times out
// on macOS ("Timed out while evaluating UI query"), including `.other`.

/// Settings window. Locators assume the window is up, except `open(in:)`.
/// Opening the window and finding it live on `MediaTesting.SettingsPage`.
@MainActor
final class SettingsPage: MediaTesting.SettingsPage {
    override class var menuTitle: String { "MKVForge" }

    /// Section header "MKVToolNix". Exact label, value, title, or identifier
    /// `mkvToolNixSection`. A grouped Form header is often a group title, not a
    /// static text. Exact, so "Get MKVToolNix, opens in browser" does not pass.
    var mkvToolNixSection: XCUIElement {
        let candidates = mkvToolNixSectionCandidates()
        return candidates.first { $0.exists } ?? candidates[0]
    }

    var sendNotificationToggle: XCUIElement {
        control(named: "Send a notification")
    }

    var bounceDockIconToggle: XCUIElement {
        control(named: "Bounce the Dock icon")
    }

    /// The Remux switch. Same lookup as the finish switches.
    var matchOnMKANameToggle: XCUIElement {
        control(named: "Match on MKA Name")
    }

    /// The Scanning switch. Same lookup as the other switches. It starts off.
    var scanChildFoldersToggle: XCUIElement {
        control(named: "Scan child folders")
    }

    /// The Cancel switch. Same lookup as the other switches. It starts off.
    var cancelStopsImmediatelyToggle: XCUIElement {
        control(named: "Cancel stops the current file immediately")
    }

    /// Experimental. Identifier `twoFilesAtATime`, label "Two files at a time". It starts off.
    var twoFilesAtATimeToggle: XCUIElement {
        let identified = root.switches["twoFilesAtATime"]
        if identified.exists { return identified }
        return control(named: "Two files at a time")
    }

    func clickSendNotification() {
        clickControl(named: "Send a notification", message: "The Send a notification toggle never showed up")
    }

    func clickBounceDockIcon() {
        clickControl(named: "Bounce the Dock icon", message: "The Bounce the Dock icon toggle never showed up")
    }

    func clickMatchOnMKAName() {
        clickControl(named: "Match on MKA Name", message: "The Match on MKA Name toggle never showed up")
    }

    func clickScanChildFolders() {
        clickControl(named: "Scan child folders", message: "The Scan child folders toggle never showed up")
    }

    func clickCancelStopsImmediately() {
        clickControl(
            named: "Cancel stops the current file immediately",
            message: "The Cancel stops the current file immediately toggle never showed up"
        )
    }

    func clickTwoFilesAtATime() {
        clickControl(named: "Two files at a time", message: "The Two files at a time toggle never showed up")
    }

    /// Navigation title `MKVForge Settings` is up, either as the window title
    /// or as a static text in that window. Does not query the whole app.
    func waitForSettingsChrome(timeout: TimeInterval = UITestTimeout.standard) {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if Self.windowShowsNavigationTitle(root) || navigationTitle.exists {
                return
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        }
        let title = root.exists ? root.title : "(no window whose title contains Settings)"
        let label = root.exists ? root.label : ""
        XCTFail(
            "The navigation title MKVForge Settings never showed up. Window title '\(title)' label '\(label)'."
        )
    }

    func requireMKVToolNixSection(
        timeout: TimeInterval = UITestTimeout.standard,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        guard UITestWait.firstExisting(mkvToolNixSectionCandidates(), timeout: timeout) != nil else {
            XCTFail(
                "The MKVToolNix section never showed up. \(Self.mkvToolNixDiagnostics(root: root))",
                file: file,
                line: line
            )
            return
        }
    }

    func requireExperimentalSection(
        timeout: TimeInterval = UITestTimeout.standard,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let types: [XCUIElement.ElementType] = [.staticText, .group]
        let candidates = UITestQuery.identified("experimentalSection", in: root, types: types)
            + UITestQuery.identified("Experimental", in: root, types: types)
            + [
                root.staticTexts.matchingLabelOrValue(equalTo: "Experimental").firstMatch,
                root.groups.matchingLabelOrValue(equalTo: "Experimental").firstMatch,
            ]
        guard UITestWait.firstExisting(candidates, timeout: timeout) != nil else {
            XCTFail("The Experimental section never showed up", file: file, line: line)
            return
        }
    }

    func requireTwoFilesAtATimeToggle(
        timeout: TimeInterval = UITestTimeout.standard,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let identified = root.switches["twoFilesAtATime"]
        let candidates = [identified] + controlCandidates(named: "Two files at a time")
        guard UITestWait.firstExisting(candidates, timeout: timeout) != nil else {
            XCTFail("The Two files at a time switch never showed up", file: file, line: line)
            return
        }
    }

    func requireCancelStopsImmediatelyToggle(
        timeout: TimeInterval = UITestTimeout.standard,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        requireControl(
            named: "Cancel stops the current file immediately",
            message: "The Cancel stops the current file immediately switch never showed up",
            timeout: timeout,
            file: file,
            line: line
        )
    }

    func requireScanChildFoldersToggle(
        timeout: TimeInterval = UITestTimeout.standard,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        requireControl(
            named: "Scan child folders",
            message: "The Scan child folders switch never showed up",
            timeout: timeout,
            file: file,
            line: line
        )
    }

    func requireMatchOnMKANameToggle(
        timeout: TimeInterval = UITestTimeout.standard,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        requireControl(
            named: "Match on MKA Name",
            message: "The Match on MKA Name switch never showed up",
            timeout: timeout,
            file: file,
            line: line
        )
    }

    func requireSendNotificationToggle(
        timeout: TimeInterval = UITestTimeout.standard,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        requireControl(
            named: "Send a notification",
            message: "The Send a notification switch never showed up",
            timeout: timeout,
            file: file,
            line: line
        )
    }

    func requireBounceDockIconToggle(
        timeout: TimeInterval = UITestTimeout.standard,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        requireControl(
            named: "Bounce the Dock icon",
            message: "The Bounce the Dock icon switch never showed up",
            timeout: timeout,
            file: file,
            line: line
        )
    }

    /// `true` is on, `false` is off, `nil` when the control is missing or its value
    /// is not `1`/`0` or `on`/`off`.
    func switchValue(named name: String) -> Bool? {
        let toggle = control(named: name)
        guard toggle.exists else { return nil }
        return toggle.switchIsOn
    }

    /// The Settings bindings write on the next main-actor turn, so this polls.
    func waitUntilSwitch(
        named name: String,
        isOn expected: Bool,
        timeout: TimeInterval = UITestTimeout.standard,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let deadline = Date().addingTimeInterval(timeout)
        var latest = "missing"
        while Date() < deadline {
            let toggle = control(named: name)
            if toggle.exists {
                latest = toggle.value.map { "\($0)" } ?? "nil"
                if toggle.switchIsOn == expected {
                    return
                }
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        }
        XCTFail(
            "\(name) did not read \(expected ? "on" : "off"). Value was \(latest).",
            file: file,
            line: line
        )
    }

    /// Accepts `Found · …` or `Not found`. Does not assert a version number.
    func assertToolStatusFoundOrNotFound(
        timeout: TimeInterval = UITestTimeout.standard,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let foundPrefix = "Found \u{00B7}"
        let found = root.staticTexts.matching(
            NSPredicate(format: "label BEGINSWITH %@ OR value BEGINSWITH %@", foundPrefix, foundPrefix)
        ).firstMatch
        let missing = root.staticTexts.matchingLabelOrValue(equalTo: "Not found").firstMatch
        guard UITestWait.firstExisting([found, missing], timeout: timeout) != nil else {
            XCTFail(
                "The mkvmerge status did not show Found · or Not found",
                file: file,
                line: line
            )
            return
        }
    }

    /// Enabled only after a chosen override. This launch has none, so it stays disabled.
    /// Does not click the button.
    func assertUseAutomaticDisabled(
        timeout: TimeInterval = UITestTimeout.standard,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        guard let button = UITestWait.firstExisting(buttonCandidates(titled: "Use Automatic"), timeout: timeout) else {
            XCTFail("Use Automatic never showed up", file: file, line: line)
            return
        }
        XCTAssertFalse(button.isEnabled, "Use Automatic enables only after a chosen override", file: file, line: line)
    }

    /// Present so the row is on screen. Does not click it. The ellipsis is U+2026.
    /// Label equality skips the folder-panel buttons, whose label is
    /// `Choose Source folder` and whose title is still `Choose…`.
    func assertChooseButtonPresent(
        timeout: TimeInterval = UITestTimeout.standard,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        guard UITestWait.firstExisting(buttonCandidates(titled: "Choose…"), timeout: timeout) != nil else {
            XCTFail("Choose… never showed up", file: file, line: line)
            return
        }
    }

    /// Identifier, or the whole label, value, or title. Not a contains match.
    /// The subscript matches identifier, label, or title and does not read `value`.
    /// A grouped form header is often a group, not a static text. `.other` is omitted:
    /// that snapshot times out. Queries stay on `root` so they re-resolve while the
    /// window is opening. They are not gated on `root.exists` at creation.
    private func mkvToolNixSectionCandidates() -> [XCUIElement] {
        let types: [XCUIElement.ElementType] = [.staticText, .group]
        return UITestQuery.identified("mkvToolNixSection", in: root, types: types)
            + UITestQuery.identified("MKVToolNix", in: root, types: types)
            + [
                root.staticTexts.matchingLabelOrValue(equalTo: "MKVToolNix").firstMatch,
                root.groups.matchingLabelOrValue(equalTo: "MKVToolNix").firstMatch,
            ]
    }

    /// The navigation title as a static text inside the Settings window.
    /// `exists` re-evaluates, so the window can appear later.
    private var navigationTitle: XCUIElement {
        root.staticTexts.matchingLabelOrValue(equalTo: "MKVForge Settings").firstMatch
    }

    /// Headings that mention MKV, for a failed section check. Not the assertion.
    /// Stays on the Settings window. An app-wide `.other` snapshot times out.
    private static func mkvToolNixDiagnostics(root: XCUIElement) -> String {
        let predicate = NSPredicate(
            format: "identifier == %@ OR label CONTAINS %@ OR value CONTAINS %@ OR title CONTAINS %@",
            "mkvToolNixSection", "MKV", "MKV", "MKV"
        )
        let types: [XCUIElement.ElementType] = [.staticText, .group, .link, .button]
        let hits = root.exists ? UITestQuery.all(matching: predicate, in: root, types: types) : []
        let described = hits.prefix(8).map { element -> String in
            let value = element.value.map { "\($0)" } ?? ""
            return "label='\(element.label)' title='\(element.title)' value='\(value)' id='\(element.identifier)'"
        }
        let title = root.exists ? root.title : "(no window whose title contains Settings)"
        let listed = described.isEmpty ? "(none)" : described.joined(separator: "; ")
        return "Window title '\(title)'. MKV elements: \(listed)"
    }

    private static func windowShowsNavigationTitle(_ window: XCUIElement) -> Bool {
        guard window.exists else { return false }
        return window.title.contains("MKVForge Settings") || window.label.contains("MKVForge Settings")
    }

    /// Switches and checkboxes only. A caption that contains the name must not pass
    /// as the switch. Each settings switch sets `accessibilityLabel` to its name
    /// (the subtitle is a hint), so `label CONTAINS` matches that name.
    ///
    /// Do not read `value` here. A switch's value is `1` or `0`, and
    /// `value CONTAINS` makes the snapshot time out
    /// ("Timed out while evaluating UI query").
    private func controlCandidates(named name: String) -> [XCUIElement] {
        let named = NSPredicate(format: "label CONTAINS %@ OR title == %@", name, name)
        return [
            root.switches.matching(named).firstMatch,
            root.checkBoxes.matching(named).firstMatch,
        ]
    }

    private func control(named name: String) -> XCUIElement {
        let candidates = controlCandidates(named: name)
        return candidates.first { $0.exists } ?? candidates[0]
    }

    private func requireControl(
        named name: String,
        message: String,
        timeout: TimeInterval,
        file: StaticString,
        line: UInt
    ) {
        guard UITestWait.firstExisting(controlCandidates(named: name), timeout: timeout) != nil else {
            XCTFail(message, file: file, line: line)
            return
        }
    }

    private func clickControl(named name: String, message: String) {
        guard let toggle = UITestWait.firstExisting(controlCandidates(named: name), timeout: UITestTimeout.standard) else {
            XCTFail(message)
            return
        }
        toggle.click()
    }

    private func buttonCandidates(titled name: String) -> [XCUIElement] {
        let exactLabel = NSPredicate(format: "label == %@", name)
        let labelOrTitle = NSPredicate(format: "label == %@ OR title == %@", name, name)
        return [
            root.buttons.matching(exactLabel).firstMatch,
            root.buttons.matching(labelOrTitle).firstMatch,
        ]
    }
}
