import Foundation
import XCTest

/// Linux-safe contract for the macOS-only MP4SubRipUI extraction (issue #213).
/// Reads the package, project, workflow, and UI sources as text so `swift test` still runs on Linux.
final class MP4SubRipUIConcurrencyContractTests: XCTestCase {
    private var appRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    private var repoRoot: URL {
        appRoot
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    private let movedUIFiles = [
        "AppModel.swift",
        "ContentView.swift",
        "SettingsView.swift",
        "DebugLogSupport.swift",
        "UITestingLaunch.swift",
        "SubtitleQuickLook.swift",
        "WindowEvents.swift"
    ]

    func testPackageSwiftDeclaresMacOSOnlyMP4SubRipUI() throws {
        let text = try contents("Package.swift")
        let mac = try macosBranch(of: text)
        let linux = try linuxBranch(of: text)

        XCTAssertTrue(mac.contains(".library(name: \"MP4SubRipUI\", targets: [\"MP4SubRipUI\"])"))
        XCTAssertTrue(mac.contains("name: \"MP4SubRipUI\""))
        XCTAssertTrue(mac.contains("\"MP4SubRipCore\""))
        XCTAssertTrue(mac.contains(".product(name: \"MediaCore\", package: \"MediaForge\")"))
        XCTAssertTrue(mac.contains(".product(name: \"MediaUI\", package: \"MediaForge\")"))
        XCTAssertTrue(text.contains("+ mp4SubRipUIProducts"))
        XCTAssertTrue(text.contains("+ mp4SubRipUITargets"))

        XCTAssertTrue(linux.contains("mp4SubRipUIProducts: [Product] = []"))
        XCTAssertTrue(linux.contains("mp4SubRipUITargets: [Target] = []"))
        XCTAssertFalse(linux.contains("MP4SubRipUI"))
    }

    func testMovedUIFilesLiveUnderMP4SubRipUIAndLeaveTheAppTarget() throws {
        for name in movedUIFiles {
            XCTAssertTrue(
                exists("Sources/MP4SubRipUI/\(name)"),
                "Expected Sources/MP4SubRipUI/\(name)"
            )
            XCTAssertFalse(
                exists("App/\(name)"),
                "App/\(name) must be moved, not copied"
            )
        }

        let model = try contents("Sources/MP4SubRipUI/AppModel.swift")
        let content = try contents("Sources/MP4SubRipUI/ContentView.swift")
        let settings = try contents("Sources/MP4SubRipUI/SettingsView.swift")
        XCTAssertNotNil(model.range(of: #"public\s+(final\s+)?class\s+AppModel"#, options: .regularExpression))
        XCTAssertTrue(content.contains("public struct ContentView"))
        XCTAssertTrue(settings.contains("public struct SettingsView"))

        let joined = try uiSourcesJoined()
        XCTAssertNotNil(
            joined.range(
                of: #"public\s+(final\s+)?(class|struct|enum)\s+SubtitleQuickLook"#,
                options: .regularExpression
            )
        )
        XCTAssertNotNil(
            joined.range(
                of: #"public\s+(final\s+)?(class|struct|enum)\s+QueueWindow"#,
                options: .regularExpression
            )
        )
        for name in movedUIFiles {
            let file = try contents("Sources/MP4SubRipUI/\(name)")
            XCTAssertTrue(file.contains("public"), "\(name) needs a public surface for the app and a future host")
        }
    }

    func testStandaloneAppKeepsMainDelegateAndProxy() throws {
        XCTAssertTrue(exists("App/MP4SubRipApp.swift"))
        XCTAssertTrue(exists("App/AppDelegate.swift"))
        XCTAssertTrue(exists("App/SafeWindowDelegateProxy.swift"))

        let app = try contents("App/MP4SubRipApp.swift")
        XCTAssertTrue(app.contains("@main"))
        XCTAssertTrue(app.contains("import MP4SubRipUI"))
        XCTAssertTrue(app.contains("@State"))
        XCTAssertTrue(app.contains("deliverFiles"))
        XCTAssertTrue(app.contains("AppDelegate"))

        let delegate = try contents("App/AppDelegate.swift")
        XCTAssertTrue(delegate.contains("import MP4SubRipUI"))
        XCTAssertTrue(delegate.contains("SubtitleQuickLook.shared"))
        XCTAssertNil(
            delegate.range(
                of: #"(enum|struct|class)\s+QueueWindow"#,
                options: .regularExpression
            ),
            "QueueWindow moves to MP4SubRipUI; the app may still call it"
        )
        XCTAssertFalse(delegate.contains("SafeWindowDelegateProxy"))

        let proxy = try contents("App/SafeWindowDelegateProxy.swift")
        XCTAssertNotNil(
            proxy.range(
                of: #"class\s+SafeWindowDelegateProxy"#,
                options: .regularExpression
            )
        )

        let joined = try uiSourcesJoined()
        XCTAssertFalse(joined.contains("AppDelegate"))
        XCTAssertFalse(joined.contains("SafeWindowDelegateProxy"))
        XCTAssertTrue(joined.contains("deliverFiles"))
    }

    func testProjectYmlLinksMP4SubRipUIFromCorePackage() throws {
        let yml = try contents("App/project.yml")
        XCTAssertNotNil(
            yml.range(
                of: #"package:\s*CorePackage\s+product:\s*MP4SubRipUI"#,
                options: .regularExpression
            )
        )
        XCTAssertNotNil(
            yml.range(
                of: #"MARKETING_VERSION:\s*"\d+\.\d+\.\d+""#,
                options: .regularExpression
            ),
            "project.yml must declare MARKETING_VERSION as x.y.z"
        )
        XCTAssertNotNil(
            yml.range(
                of: #"CURRENT_PROJECT_VERSION:\s*"\d+""#,
                options: .regularExpression
            ),
            "project.yml must declare CURRENT_PROJECT_VERSION as a build number"
        )
    }

    func testSettingsKeysAndInjectedDefaultsStayIndependent() throws {
        let joined = try uiSourcesJoined()
        XCTAssertTrue(joined.contains("outputPlacement"))
        XCTAssertTrue(joined.contains("outputFolder"))
        XCTAssertTrue(
            joined.contains("defaults: UserDefaults = .standard")
                || joined.contains("defaults: UserDefaults = UserDefaults.standard")
        )
        let routesStore = joined.range(
            of: #"FFmpegSettings\.defaultsStore\s*=\s*defaults"#,
            options: .regularExpression
        ) != nil
        let routesInitializer = joined.range(
            of: #"FFmpegSettings\s*\(\s*defaults\s*:"#,
            options: .regularExpression
        ) != nil
        XCTAssertTrue(
            routesStore || routesInitializer,
            "FFmpegSettings must take the injected UserDefaults store"
        )

        let suiteAName = "MP4SubRipUIContractA-\(UUID().uuidString)"
        let suiteBName = "MP4SubRipUIContractB-\(UUID().uuidString)"
        let suiteA = try XCTUnwrap(UserDefaults(suiteName: suiteAName))
        let suiteB = try XCTUnwrap(UserDefaults(suiteName: suiteBName))
        suiteA.removePersistentDomain(forName: suiteAName)
        suiteB.removePersistentDomain(forName: suiteBName)
        suiteA.set("next-to-source", forKey: "outputPlacement")
        suiteA.set("/tmp/mp4subrip-a", forKey: "outputFolder")
        suiteB.set("chosen-folder", forKey: "outputPlacement")
        suiteB.set("/tmp/mp4subrip-b", forKey: "outputFolder")
        XCTAssertEqual(suiteA.string(forKey: "outputPlacement"), "next-to-source")
        XCTAssertEqual(suiteB.string(forKey: "outputPlacement"), "chosen-folder")
        XCTAssertEqual(suiteA.string(forKey: "outputFolder"), "/tmp/mp4subrip-a")
        XCTAssertEqual(suiteB.string(forKey: "outputFolder"), "/tmp/mp4subrip-b")
        XCTAssertNotEqual(
            suiteA.string(forKey: "outputPlacement"),
            suiteB.string(forKey: "outputPlacement")
        )
        XCTAssertNotEqual(
            suiteA.string(forKey: "outputFolder"),
            suiteB.string(forKey: "outputFolder")
        )
    }

    /// Swift 6 rejects a global `UserDefaults` store. `defaults` (or the whole
    /// `UITestingLaunch` type) must be `@MainActor`, with no isolation opt-out.
    func testUITestingLaunchDefaultsAreMainActorIsolated() throws {
        let source = try contents("Sources/MP4SubRipUI/UITestingLaunch.swift")
        let propertyIsolated = source.range(
            of: #"@MainActor(?:[\s\n]+)public\s+static\s+let\s+defaults\b"#,
            options: .regularExpression
        ) != nil
        let typeIsolated = source.range(
            of: #"@MainActor(?:[\s\n]+)public\s+enum\s+UITestingLaunch\b"#,
            options: .regularExpression
        ) != nil
        XCTAssertTrue(
            propertyIsolated || typeIsolated,
            "UITestingLaunch.defaults must be @MainActor-isolated"
        )
        XCTAssertFalse(
            source.contains("nonisolated(unsafe)"),
            "UITestingLaunch must not opt out with nonisolated(unsafe)"
        )
        XCTAssertFalse(
            source.contains("@unchecked Sendable"),
            "UITestingLaunch must not opt out with @unchecked Sendable"
        )
    }

    func testSubtitleQuickLookDataSourceMethodsAreNonisolated() throws {
        let source = try contents("Sources/MP4SubRipUI/SubtitleQuickLook.swift")
        XCTAssertFalse(
            source.contains("@preconcurrency"),
            "SubtitleQuickLook must not use @preconcurrency"
        )
        XCTAssertFalse(
            source.contains("nonisolated(unsafe)"),
            "SubtitleQuickLook must not opt out with nonisolated(unsafe)"
        )
        XCTAssertNotNil(
            source.range(
                of: #"nonisolated\s+public\s+func\s+numberOfPreviewItems\s*\(\s*in\s+\w+\s*:"#,
                options: .regularExpression
            ),
            "numberOfPreviewItems(in:) must be a nonisolated QLPreviewPanelDataSource method"
        )
        XCTAssertNotNil(
            source.range(
                of: #"nonisolated\s+public\s+func\s+previewPanel\s*\("#,
                options: .regularExpression
            ),
            "previewPanel(_:previewItemAt:) must be a nonisolated QLPreviewPanelDataSource method"
        )
        XCTAssertTrue(
            source.contains("OSAllocatedUnfairLock<[URL]>(initialState: [])"),
            "preview URLs must live in a Sendable OSAllocatedUnfairLock"
        )
        XCTAssertNil(
            source.range(
                of: #"withLock\s*\{[^}]*->\s*QLPreviewItem"#,
                options: .regularExpression
            ),
            "SubtitleQuickLook must not return QLPreviewItem from withLock"
        )
    }

    /// Mac strict concurrency: `\\.queueCommands` is a public focus value on
    /// `MP4SubRipUI` (the app target cannot see a private `FocusedValues` extension),
    /// and `languageName` is `nonisolated static` so it can be passed as
    /// `@Sendable (String) -> String?`.
    func testQueueCommandsFocusAndLanguageNameAreSendable() throws {
        let joined = try uiSourcesJoined()
        XCTAssertNotNil(
            joined.range(of: #"extension\s+FocusedValues"#, options: .regularExpression),
            "FocusedValues.queueCommands must be defined in Sources/MP4SubRipUI"
        )
        XCTAssertNotNil(
            joined.range(
                of: #"public\s+var\s+queueCommands\s*:\s*CommandState\?"#,
                options: .regularExpression
            ),
            "FocusedValues.queueCommands must be public in Sources/MP4SubRipUI"
        )
        let app = try contents("App/MP4SubRipApp.swift")
        XCTAssertNil(
            app.range(of: #"struct\s+QueueCommandFocusKey"#, options: .regularExpression),
            "QueueCommandFocusKey moves to MP4SubRipUI; the app keeps using queueCommands"
        )
        let content = try contents("Sources/MP4SubRipUI/ContentView.swift")
        var rest = content.startIndex..<content.endIndex
        XCTAssertFalse(
            content.contains("languageName: Self.languageName"),
            "pass { Self.languageName($0) } so Swift infers @Sendable (String) -> String?"
        )
        XCTAssertEqual(
            content.components(separatedBy: "{ Self.languageName($0) }").count - 1,
            3,
            "track chips, column help, and row help must pass a Sendable languageName closure"
        )
        XCTAssertNil(
            content.range(
                of: #"\[weak self\] note in\s+Task \{ @MainActor in"#,
                options: .regularExpression
            ),
            "text-editing notifications must not capture note across Task { @MainActor in }"
        )
        XCTAssertFalse(
            content.contains("MainActor.assumeIsolated"),
            "ContentView must not hop with MainActor.assumeIsolated"
        )
        var languageNameCount = 0
        let pattern = #"nonisolated\s+(?:private\s+)?static\s+func\s+languageName\s*\("#
        while let found = content.range(of: pattern, options: .regularExpression, range: rest) {
            languageNameCount += 1
            rest = found.upperBound..<content.endIndex
        }
        XCTAssertEqual(
            languageNameCount,
            2,
            "languageName in ContentView.swift must be nonisolated static"
        )
    }

    func testUISourcesAvoidConcurrencySuppressions() throws {
        let files = try uiSwiftFiles()
        XCTAssertFalse(files.isEmpty)
        for file in files {
            let text = try String(contentsOf: file, encoding: .utf8)
            XCTAssertFalse(
                text.contains("MainActor.assumeIsolated"),
                file.lastPathComponent
            )
            XCTAssertFalse(
                text.contains("@unchecked Sendable"),
                file.lastPathComponent
            )
            XCTAssertFalse(
                text.contains("@preconcurrency"),
                file.lastPathComponent
            )
        }
    }

    func testWorkflowBuildsMP4SubRipUIWithStrictConcurrency() throws {
        let workflow = try String(
            contentsOf: repoRoot.appendingPathComponent(".github/workflows/mp4subrip.yml"),
            encoding: .utf8
        )
        XCTAssertTrue(
            workflow.contains(
                "swift build --target MP4SubRipUI -Xswiftc -strict-concurrency=complete -Xswiftc -warnings-as-errors"
            )
        )
    }

    func testAgentsNotesMacOSOnlyUILibrary() throws {
        let agents = try contents("AGENTS.md")
        XCTAssertTrue(agents.contains("MP4SubRipUI"))
        XCTAssertTrue(agents.contains("SafeWindowDelegateProxy"))
        XCTAssertTrue(agents.contains("AppDelegate"))
    }

    // MARK: - Helpers

    private func contents(_ relative: String) throws -> String {
        let url = appRoot.appendingPathComponent(relative)
        return try String(contentsOf: url, encoding: .utf8)
    }

    private func exists(_ relative: String) -> Bool {
        FileManager.default.fileExists(atPath: appRoot.appendingPathComponent(relative).path)
    }

    private func macosBranch(of text: String) throws -> String {
        guard let start = text.range(of: "#if os(macOS)"),
              let elseRange = text.range(of: "#else", range: start.upperBound..<text.endIndex)
        else {
            XCTFail("Package.swift needs #if os(macOS) / #else around MP4SubRipUI")
            return ""
        }
        return String(text[start.upperBound..<elseRange.lowerBound])
    }

    private func linuxBranch(of text: String) throws -> String {
        guard let elseRange = text.range(of: "#else"),
              let endRange = text.range(of: "#endif", range: elseRange.upperBound..<text.endIndex)
        else {
            XCTFail("Package.swift needs an #else / #endif so Linux omits MP4SubRipUI")
            return ""
        }
        return String(text[elseRange.upperBound..<endRange.lowerBound])
    }

    private func uiSwiftFiles() throws -> [URL] {
        let dir = appRoot.appendingPathComponent("Sources/MP4SubRipUI")
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: dir.path, isDirectory: &isDirectory),
              isDirectory.boolValue
        else {
            XCTFail("Missing Sources/MP4SubRipUI")
            return []
        }
        return try FileManager.default.contentsOfDirectory(
            at: dir,
            includingPropertiesForKeys: nil
        )
        .filter { $0.pathExtension == "swift" }
        .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    private func uiSourcesJoined() throws -> String {
        try uiSwiftFiles().map { try String(contentsOf: $0, encoding: .utf8) }.joined(separator: "\n")
    }
}
