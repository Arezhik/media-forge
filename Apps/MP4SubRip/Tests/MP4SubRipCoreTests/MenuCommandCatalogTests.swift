import XCTest
@testable import MP4SubRipCore

final class MenuCommandCatalogTests: XCTestCase {
    func testEachShortcutMatchesItsMenuCommand() {
        let expected: [(MenuShortcut, MenuCommand)] = [
            (MenuShortcut(key: "o", command: true), .addFiles),
            (MenuShortcut(key: "return", command: true), .extract),
            (MenuShortcut(key: "r", command: true), .extract),
            (MenuShortcut(key: ".", command: true), .stop),
            (MenuShortcut(key: "delete"), .remove),
            (MenuShortcut(key: "a", command: true), .selectAll),
            (MenuShortcut(key: "k", command: true, shift: true), .clearProcessed),
            (MenuShortcut(key: "delete", command: true, option: true), .clearAllFinished),
            (MenuShortcut(key: "o", command: true, shift: true), .chooseOutput),
            (MenuShortcut(key: "r", command: true, shift: true), .revealOutput),
            (MenuShortcut(key: " "), .quickLook)
        ]
        for (shortcut, command) in expected {
            XCTAssertEqual(MenuCommandCatalog.command(matching: shortcut), command, shortcut.key)
        }
        XCTAssertEqual(
            MenuCommandCatalog.visibleShortcut(for: .extract, in: .file),
            MenuShortcut(key: "return", command: true)
        )
        XCTAssertEqual(
            MenuCommandCatalog.visibleShortcut(for: .revealOutput, in: .queue),
            MenuShortcut(key: "r", command: true, shift: true)
        )
        XCTAssertNil(MenuCommandCatalog.visibleShortcut(for: .remove, in: .queue))
        XCTAssertEqual(
            MenuCommandCatalog.visibleShortcut(for: .remove, in: .edit),
            MenuShortcut(key: "delete")
        )
    }

    func testShortcutsDoNotCollide() {
        var seen: [MenuShortcut: MenuCommand] = [:]
        for command in MenuCommand.allCases {
            for shortcut in MenuCommandCatalog.shortcuts(for: command) {
                XCTAssertNil(seen[shortcut], "\(shortcut.key) is \(command) and \(String(describing: seen[shortcut]))")
                seen[shortcut] = command
            }
        }
        XCTAssertTrue(MenuCommandCatalog.isSettings(MenuCommandCatalog.settingsShortcut))
        XCTAssertEqual(MenuCommandCatalog.settingsControl, "SettingsLink")
        XCTAssertNil(MenuCommandCatalog.command(matching: MenuCommandCatalog.settingsShortcut))
    }

    func testMenusListTheSameActionsAsTheToolbar() {
        XCTAssertEqual(
            MenuCommandCatalog.commands(in: .file, isRunning: false),
            [.addFiles, .chooseOutput, .extract, .cancelAll, .clearProcessed, .clearAllFinished, .quickLook]
        )
        XCTAssertEqual(
            MenuCommandCatalog.commands(in: .file, isRunning: true),
            [.addFiles, .chooseOutput, .stop, .cancelAll, .clearProcessed, .clearAllFinished, .quickLook]
        )
        XCTAssertEqual(MenuCommandCatalog.commands(in: .edit, isRunning: false), [.selectAll, .remove])
        XCTAssertEqual(
            MenuCommandCatalog.commands(in: .queue, isRunning: false),
            [.retry, .revealOutput, .showVideo, .openSubtitle, .showError, .remove]
        )
        let listed = Set(MenuBarSection.allCases.flatMap {
            MenuCommandCatalog.commands(in: $0, isRunning: false)
                + MenuCommandCatalog.commands(in: $0, isRunning: true)
        })
        for command in MenuCommandCatalog.toolbarCommands {
            XCTAssertTrue(listed.contains(command), String(describing: command))
        }
        XCTAssertEqual(MenuCommandCatalog.title(.addFiles, section: .file), "Add Files")
        XCTAssertEqual(MenuCommandCatalog.title(.remove, section: .edit), "Remove")
        XCTAssertEqual(MenuCommandCatalog.title(.remove, section: .queue), "Remove from Queue")
    }

    func testContextMenuUsesTheSpecTitlesAndHidesWhatDoesNotApply() {
        let done = QueueItem(path: "/b.mp4", status: .done(written: ["/b.srt"], skippedExists: []))
        let failed = QueueItem(path: "/a.mp4", status: .failed(reason: "x"))
        let commands = MenuCommandCatalog.contextCommands(RowActionSet.forSelection([done], ids: [done.id]))
        XCTAssertEqual(commands, [.revealOutput, .showVideo, .openSubtitle, .remove])
        XCTAssertEqual(commands.map(MenuCommandCatalog.contextTitle), [
            "Reveal Output", "Show Video", "Open Subtitle", "Remove"
        ])
        let failedCommands = MenuCommandCatalog.contextCommands(RowActionSet.forSelection([failed], ids: [failed.id]))
        XCTAssertEqual(failedCommands, [.showVideo, .retry, .showError, .remove])
        XCTAssertEqual(MenuCommandCatalog.contextTitle(.showError), "Show Error…")
        XCTAssertEqual(MenuCommandCatalog.contextCommands(RowActionSet()), [])
    }

    func testNoWindowDisablesRowActions() {
        let item = QueueItem(path: "/a.mp4", status: .failed(reason: "x"))
        let flags = CommandFlags.from([item], selection: [item.id])
        let context = MenuContext(hasFocusedQueue: false, textFieldFocused: false, hasRows: true, flags: flags)
        for command in MenuCommandCatalog.contextOrder + [.selectAll, .addFiles, .extract, .quickLook] {
            XCTAssertFalse(MenuCommandCatalog.isEnabled(command, in: context), String(describing: command))
        }
    }

    func testNoSelectionDisablesRowActions() {
        let item = QueueItem(path: "/a.mp4", status: .failed(reason: "x"))
        let flags = CommandFlags.from([item], selection: [])
        let context = MenuContext(hasFocusedQueue: true, textFieldFocused: false, hasRows: true, flags: flags)
        for command in MenuCommandCatalog.contextOrder {
            XCTAssertFalse(MenuCommandCatalog.isEnabled(command, in: context), String(describing: command))
        }
        XCTAssertFalse(MenuCommandCatalog.isEnabled(.quickLook, in: context))
        XCTAssertTrue(MenuCommandCatalog.isEnabled(.addFiles, in: context))
        XCTAssertTrue(MenuCommandCatalog.isEnabled(.selectAll, in: context))
        XCTAssertFalse(MenuCommandCatalog.isEnabled(.selectAll, in: MenuContext(
            hasFocusedQueue: true,
            textFieldFocused: false,
            hasRows: false,
            flags: CommandFlags()
        )))
    }

    func testTextFieldKeepsDeleteSelectAllAndSpace() {
        XCTAssertFalse(MenuCommandCatalog.performsQueueAction(.remove, textFieldFocused: true))
        XCTAssertFalse(MenuCommandCatalog.performsQueueAction(.selectAll, textFieldFocused: true))
        XCTAssertFalse(MenuCommandCatalog.performsQueueAction(.quickLook, textFieldFocused: true))
        XCTAssertTrue(MenuCommandCatalog.performsQueueAction(.extract, textFieldFocused: true))
        XCTAssertTrue(MenuCommandCatalog.performsQueueAction(.addFiles, textFieldFocused: true))
        XCTAssertTrue(MenuCommandCatalog.performsQueueAction(.remove, textFieldFocused: false))

        let item = QueueItem(path: "/a.mp4", status: .waiting)
        let flags = CommandFlags.from([item], selection: [item.id])
        let editing = MenuContext(hasFocusedQueue: true, textFieldFocused: true, hasRows: true, flags: flags)
        XCTAssertFalse(MenuCommandCatalog.isEnabled(.remove, in: editing))
        XCTAssertFalse(MenuCommandCatalog.isEnabled(.selectAll, in: editing))
        XCTAssertFalse(MenuCommandCatalog.isEnabled(.quickLook, in: editing))
        XCTAssertTrue(MenuCommandCatalog.isEnabled(.extract, in: editing))
    }

    func testProgressTickDoesNotChangeMenuEnablement() {
        let id = UUID()
        let early = QueueItem(id: id, path: "/a.mp4", status: .working(completed: 1, total: 100))
        let late = QueueItem(id: id, path: "/a.mp4", status: .working(completed: 90, total: 100))
        let earlyFlags = CommandFlags.from([early], isRunning: true, selection: [id])
        let lateFlags = CommandFlags.from([late], isRunning: true, selection: [id])
        XCTAssertEqual(earlyFlags, lateFlags)
        let earlyContext = MenuContext(hasFocusedQueue: true, textFieldFocused: false, hasRows: true, flags: earlyFlags)
        let lateContext = MenuContext(hasFocusedQueue: true, textFieldFocused: false, hasRows: true, flags: lateFlags)
        for command in MenuCommand.allCases {
            XCTAssertEqual(
                MenuCommandCatalog.isEnabled(command, in: earlyContext),
                MenuCommandCatalog.isEnabled(command, in: lateContext),
                String(describing: command)
            )
        }
        XCTAssertTrue(MenuCommandCatalog.isEnabled(.stop, in: earlyContext))
        XCTAssertFalse(MenuCommandCatalog.isEnabled(.extract, in: earlyContext))
        XCTAssertFalse(MenuCommandCatalog.isEnabled(.remove, in: earlyContext))
    }
}
