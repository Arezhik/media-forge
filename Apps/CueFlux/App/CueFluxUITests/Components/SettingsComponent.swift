import MediaTesting
import XCTest

// Settings Originals. Opening uses MediaTesting.SettingsPage (the CueFlux application menu, also ⌘,).
// Locators stay here. Tests do not query the app.

/// Originals radio group. Locators assume Settings is up, except `open(in:)`.
@MainActor
final class SettingsComponent: MediaTesting.SettingsPage {
    override class var menuTitle: String { "CueFlux" }

    private static let groupID = "cueflux.settings.originals"
    private static let removedTrashID = "cueflux.settings.moveOriginalsToTrash"
    private static let optionRaws = ["folder", "trash", "replace"]

    func requireOriginalsChoices(
        timeout: TimeInterval = UITestTimeout.standard,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        guard originalsGroup(timeout: timeout) != nil else {
            XCTFail("Originals radio group never showed up", file: file, line: line)
            return
        }
        for raw in Self.optionRaws {
            guard originalsOption(raw, timeout: timeout) != nil else {
                XCTFail("Originals option .\(raw) never showed up", file: file, line: line)
                return
            }
        }
        XCTAssertTrue(
            folderIsSelected(),
            "Originals folder was not the default selection",
            file: file,
            line: line
        )
        XCTAssertFalse(
            legacyTrashSwitchExists(),
            "cueflux.settings.moveOriginalsToTrash is still in Settings",
            file: file,
            line: line
        )
    }

    private func originalsGroup(timeout: TimeInterval) -> XCUIElement? {
        UITestWait.firstExisting(identified(Self.groupID, types: groupTypes), timeout: timeout)
    }

    private func originalsOption(_ raw: String, timeout: TimeInterval) -> XCUIElement? {
        UITestWait.firstExisting(
            identified("\(Self.groupID).\(raw)", types: optionTypes),
            timeout: timeout
        )
    }

    /// The folder radio is selected, or the group value names Originals folder.
    private func folderIsSelected() -> Bool {
        if let option = originalsOption("folder", timeout: UITestTimeout.short), option.reportsSelected {
            return true
        }
        let titled = root.radioButtons.matchingLabelOrValue(equalTo: "Originals folder").firstMatch
        if titled.exists, titled.reportsSelected {
            return true
        }
        guard let group = originalsGroup(timeout: UITestTimeout.short) else { return false }
        let value = group.value as? String ?? ""
        return group.title.localizedCaseInsensitiveContains("Originals folder")
            || value.localizedCaseInsensitiveContains("Originals folder")
    }

    private func legacyTrashSwitchExists() -> Bool {
        identified(Self.removedTrashID, types: [.switch, .checkBox, .button, .radioButton, .staticText])
            .contains(where: \.exists)
    }

    private func identified(_ identifier: String, types: [XCUIElement.ElementType]) -> [XCUIElement] {
        UITestQuery.identified(identifier, in: root, types: types)
    }

    private var groupTypes: [XCUIElement.ElementType] {
        [.radioGroup, .group, .popUpButton, .other]
    }

    private var optionTypes: [XCUIElement.ElementType] {
        [.radioButton, .checkBox, .button, .staticText, .group, .other]
    }
}

extension XCUIElement {
    /// Radio buttons report `isSelected` or a switch value of on.
    fileprivate var reportsSelected: Bool {
        if isSelected { return true }
        return switchIsOn == true
    }
}
