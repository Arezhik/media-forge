import Foundation
import PGSCore
import XCTest

/// Source contract for the macOS-only PGS2SRTUI extraction (#213).
/// These checks run on Linux: they read the package manifest, project file,
/// workflow, and UI sources. They do not import AppKit or PGS2SRTUI.
final class PGS2SRTUIConcurrencyContractTests: XCTestCase {
    private let movedUIFiles = [
        "AppModel.swift",
        "BatchFeedback.swift",
        "ContentView.swift",
        "CueTextEditor.swift",
        "DebugLogSupport.swift",
        "IssueDiagnosticLog.swift",
        "ReviewWindow.swift",
        "SettingsView.swift",
        "UITestingLaunch.swift",
    ]

    private var packageRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    private var repoRoot: URL {
        packageRoot
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    func testPackageDeclaresMacOSOnlyUIAndProxy() throws {
        let manifest = try text(packageRoot.appendingPathComponent("Package.swift"))
        let split = splitMacOSConditional(manifest)
        XCTAssertFalse(split.mac.isEmpty, "Package.swift needs #if os(macOS)")
        XCTAssertFalse(split.linux.isEmpty, "Package.swift needs an #else for Linux")

        XCTAssertTrue(split.mac.contains("name: \"PGS2SRTUI\""))
        XCTAssertTrue(split.mac.contains("name: \"ReviewDelegateProxy\""))
        XCTAssertTrue(split.mac.contains("App/ReviewDelegateProxy"))
        XCTAssertTrue(split.mac.contains("publicHeadersPath: \"include\""))
        XCTAssertTrue(split.mac.contains("Sources/PGS2SRTUI"))

        for dependency in ["PGSCore", "VisionOCR", "MediaCore", "MediaUI", "ReviewDelegateProxy"] {
            XCTAssertTrue(
                split.mac.contains(dependency),
                "PGS2SRTUI macOS target must depend on \(dependency)"
            )
        }

        XCTAssertFalse(
            split.linux.contains("PGS2SRTUI"),
            "Linux manifest must not declare PGS2SRTUI"
        )
        XCTAssertFalse(
            split.linux.contains("ReviewDelegateProxy"),
            "Linux manifest must not declare ReviewDelegateProxy"
        )
    }

    func testMovedUIFilesLiveOnlyInPGS2SRTUI() throws {
        for name in movedUIFiles {
            let library = packageRoot
                .appendingPathComponent("Sources/PGS2SRTUI")
                .appendingPathComponent(name)
            let app = packageRoot
                .appendingPathComponent("App")
                .appendingPathComponent(name)
            XCTAssertTrue(FileManager.default.fileExists(atPath: library.path), library.path)
            XCTAssertFalse(FileManager.default.fileExists(atPath: app.path), app.path)
        }
    }

    func testAppEntryStaysInTheAppTarget() throws {
        let app = try text(packageRoot.appendingPathComponent("App/PGS2SRTApp.swift"))
        let delegate = try text(packageRoot.appendingPathComponent("App/AppDelegate.swift"))
        XCTAssertTrue(app.contains("@main"))
        XCTAssertTrue(app.contains("import PGS2SRTUI"))
        XCTAssertTrue(delegate.contains("import PGS2SRTUI"))
        XCTAssertTrue(delegate.contains("AppDelegate"))
        XCTAssertTrue(delegate.contains("setDeliver"))

        let ui = try concatenatedUISources()
        XCTAssertFalse(ui.contains("@main"))
        XCTAssertFalse(ui.contains("class AppDelegate"))
        XCTAssertFalse(ui.contains("AppDelegate"))
        XCTAssertFalse(ui.contains("struct Inbox"))
        XCTAssertFalse(ui.contains("class Inbox"))
    }

    func testProjectLinksUIProductWithoutCompilingProxySources() throws {
        let project = try text(packageRoot.appendingPathComponent("App/project.yml"))
        XCTAssertTrue(
            project.contains("package: PGSCorePackage"),
            "PGS2SRTUI is a product of the local package (PGSCorePackage)"
        )
        XCTAssertTrue(project.contains("product: PGS2SRTUI"))
        XCTAssertFalse(
            project.contains("SWIFT_OBJC_BRIDGING_HEADER"),
            "ReviewDelegateProxy comes from the SwiftPM target"
        )
        XCTAssertFalse(
            project.contains("path: ReviewDelegateProxy"),
            "app target must not compile ReviewDelegateProxy sources directly"
        )
        XCTAssertTrue(
            project.contains("\"ReviewDelegateProxy/**\""),
            "app target sources must keep excluding the proxy directory"
        )
        XCTAssertNotNil(
            project.range(
                of: #"MARKETING_VERSION:\s*"\d+\.\d+\.\d+""#,
                options: .regularExpression
            )
        )
        XCTAssertNotNil(
            project.range(
                of: #"CURRENT_PROJECT_VERSION:\s*"\d+""#,
                options: .regularExpression
            )
        )
        XCTAssertFalse(
            FileManager.default.fileExists(
                atPath: packageRoot.appendingPathComponent("App/PGS2SRT-Bridging-Header.h").path
            )
        )
    }

    func testPublicReviewSurfaceAndFocusedValuesLiveInUILibrary() throws {
        let ui = try concatenatedUISources()
        let publicTypes = [
            "AppModel",
            "ContentView",
            "SettingsView",
            "ReviewRoot",
            "QueueWindow",
            "UITestingLaunch",
            "IssueDiagnosticLog",
            "ReviewActions",
            "QueueActions",
        ]
        for name in publicTypes {
            let pattern = #"public\s+(?:final\s+)?(?:class|struct|enum)\s+\#(name)\b"#
            XCTAssertNotNil(
                ui.range(of: pattern, options: .regularExpression),
                "public \(name) must be declared in Sources/PGS2SRTUI"
            )
        }
        XCTAssertTrue(ui.contains("extension FocusedValues"))
        XCTAssertTrue(focusedValuesExtensionIsPublic(ui))

        let model = try uiText("AppModel.swift")
        XCTAssertNotNil(
            model.range(
                of: #"public\s+init\([\s\S]*?defaults:\s*UserDefaults"#,
                options: .regularExpression
            )
        )
        for name in [
            "cancelAll",
            "showOpenPanel",
            "hasReviewsNeedingSave",
            "discardAllUnsavedEdits",
            "saveAllReviewed",
        ] {
            XCTAssertNotNil(
                model.range(of: #"func\s+\#(name)\b"#, options: .regularExpression),
                name
            )
        }
        XCTAssertNotNil(
            model.range(of: #"var\s+isJobRunning:\s*Bool\b"#, options: .regularExpression)
        )
    }

    func testSettingsKeysStayStableAndInjectedDefaultsStayIndependent() throws {
        let model = try uiText("AppModel.swift")
        let settings = try uiText("SettingsView.swift")
        let launch = try uiText("UITestingLaunch.swift")
        let lines = launch.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        guard let index = lines.firstIndex(where: { $0.contains("static func directoryExists") }) else {
            XCTFail("UITestingLaunch.directoryExists is missing")
            return
        }
        let declaration = lines[index]
        let previous = index > 0 ? lines[index - 1] : ""
        XCTAssertTrue(
            declaration.contains("public ")
                || declaration.contains("@usableFromInline")
                || previous.contains("@usableFromInline"),
            "UITestingLaunch.directoryExists must be public or @usableFromInline so a public default argument can reference it"
        )
        XCTAssertTrue(model.contains("defaults: UserDefaults"))
        XCTAssertTrue(
            model.contains("self.defaults = defaults")
                || model.contains("let defaults = defaults")
        )
        let preferences = try text(
            packageRoot.appendingPathComponent("Sources/PGSCore/ConversionPreferences.swift")
        )
        for key in preferenceKeys {
            XCTAssertTrue(
                preferences.contains("\"\(key)\""),
                "settings key \(key) must stay unchanged"
            )
        }
        XCTAssertTrue(settings.contains("\"settingsPane\""))
        XCTAssertTrue(settings.contains("ConversionPreferenceKey"))

        let suiteA = "pgs2srt.contract.a.\(UUID().uuidString)"
        let suiteB = "pgs2srt.contract.b.\(UUID().uuidString)"
        let storeA = try XCTUnwrap(UserDefaults(suiteName: suiteA))
        let storeB = try XCTUnwrap(UserDefaults(suiteName: suiteB))
        storeA.removePersistentDomain(forName: suiteA)
        storeB.removePersistentDomain(forName: suiteB)
        defer {
            storeA.removePersistentDomain(forName: suiteA)
            storeB.removePersistentDomain(forName: suiteB)
        }
        storeA.set("ja-JP", forKey: ConversionPreferenceKey.language)
        storeA.set(3, forKey: ConversionPreferenceKey.concurrency)
        let loadedA = ConversionPreferenceStore.load(from: storeA)
        let loadedB = ConversionPreferenceStore.load(from: storeB)
        XCTAssertEqual(loadedA.language, "ja-JP")
        XCTAssertEqual(loadedA.concurrency, 3)
        XCTAssertEqual(loadedB.language, ConversionPreferences.defaultLanguage)
        XCTAssertEqual(loadedB.concurrency, ConversionPreferences.defaultConcurrency)
        XCTAssertNotEqual(loadedA.language, loadedB.language)
    }

    func testUILibraryHasNoStrictConcurrencySuppressions() throws {
        let ui = try concatenatedUISources()
        for banned in [
            "MainActor.assumeIsolated",
            "@unchecked Sendable",
            "@preconcurrency",
            "nonisolated(unsafe)",
        ] {
            XCTAssertFalse(ui.contains(banned), banned)
        }
        assertUITestingLaunchDefaultsAreIsolated(try uiText("UITestingLaunch.swift"))
        assertNoNotificationCaptureAcrossMainActorTask(ui)
    }

    func testWorkflowBuildsPGS2SRTUIWithStrictConcurrency() throws {
        let workflow = try text(repoRoot.appendingPathComponent(".github/workflows/pgs2srt.yml"))
        XCTAssertTrue(
            workflow.contains(
                "swift build --target PGS2SRTUI -Xswiftc -strict-concurrency=complete -Xswiftc -warnings-as-errors"
            )
        )
    }

    /// Mac `-warnings-as-errors` leftovers: default-argument isolation, notification
    /// delegate isolation, diagnostic globals, deprecated `onChange`, and redundant `public`.
    func testMacStrictConcurrencyWarningsStayFixed() throws {
        let model = try uiText("AppModel.swift")
        XCTAssertFalse(
            model.contains("= UITestingLaunch.defaults"),
            "resolve UITestingLaunch.defaults inside the MainActor init, not as a default argument"
        )
        XCTAssertTrue(
            model.contains("defaults ?? UITestingLaunch.defaults"),
            "AppModel init must still fall back to UITestingLaunch.defaults on the main actor"
        )
        assertNotificationDelegateMethodsAreNonisolated(model)

        let content = try uiText("ContentView.swift")
        XCTAssertFalse(
            content.contains("text[range].link ="),
            "ContentView must not form a non-Sendable AttributeScopes link key path"
        )
        XCTAssertFalse(
            content.contains("text[range].underlineStyle ="),
            "ContentView must not form a non-Sendable AttributeScopes underlineStyle key path"
        )
        XCTAssertNotNil(
            content.range(
                of: #"nonisolated(?:\s+public)?\s+static\s+func\s+==\s*\(\s*lhs:\s*QueueCommandFocus"#,
                options: .regularExpression
            ),
            "QueueCommandFocus.== must be nonisolated so Equatable does not cross the main actor"
        )

        assertDiagnosticUIStateIsMainActor(try uiText("IssueDiagnosticLog.swift"))
        assertNoDeprecatedOneArgumentOnChange(try concatenatedUISources())
        assertNoRedundantPublicMemberInPublicFocusedValues(try uiText("ReviewWindow.swift"))
    }

    /// UserDefaults key strings. A rename fails this test.
    private let preferenceKeys = [
        "outputPlacement",
        "outputFolder",
        "recognitionLanguage",
        "existingFileAction",
        "concurrency",
        "experimentalItalics",
        "chooseMKVTrack",
        "saveTiming",
        "batchNotification",
        "retryIfNoText",
        "flagLowConfidence",
        "experimental.metalGPU",
        "experimental.parallelCues",
        "experimental.parallelCuesMode",
        "experimental.parallelCuesCount",
        "experimental.parallelFiles",
        "experimental.parallelFilesMode",
        "experimental.parallelFilesCount",
        "nextToSource",
        "folder",
    ]

    private func assertUITestingLaunchDefaultsAreIsolated(_ source: String) {
        let lines = source.components(separatedBy: .newlines)
        var isolated = false
        for (index, line) in lines.enumerated() {
            let declaresDefaults = line.contains("static let defaults") || line.contains("static var defaults")
            guard declaresDefaults else { continue }
            let previous = index > 0 ? lines[index - 1] : ""
            if line.contains("@MainActor") || previous.contains("@MainActor") {
                isolated = true
            }
        }
        XCTAssertTrue(isolated, "UITestingLaunch.defaults must be @MainActor")
    }

    private func assertNoNotificationCaptureAcrossMainActorTask(_ source: String) {
        let lines = source.components(separatedBy: .newlines)
        var index = 0
        while index < lines.count {
            let line = lines[index]
            let opensTask = line.contains("Task") && line.contains("@MainActor")
            let opensOnNext = line.contains("Task")
                && index + 1 < lines.count
                && lines[index + 1].contains("@MainActor")
            if opensTask || opensOnNext {
                let end = min(lines.count, index + 30)
                let window = lines[index..<end].joined(separator: "\n")
                let capturesNotification = window.range(
                    of: #"\b(notification|note)\b"#,
                    options: .regularExpression
                ) != nil || window.range(of: #"\bNotification\b"#, options: .regularExpression) != nil
                XCTAssertFalse(
                    capturesNotification,
                    "do not capture Notification across Task { @MainActor } near line \(index + 1)"
                )
            }
            index += 1
        }
    }

    private func assertNotificationDelegateMethodsAreNonisolated(_ source: String) {
        let lines = source.components(separatedBy: .newlines)
        var inCenter = false
        var sawMethod = false
        for (index, line) in lines.enumerated() {
            if line.contains("class NotificationClickCenter") {
                inCenter = true
            }
            guard inCenter else { continue }
            if line.contains("userNotificationCenter") {
                sawMethod = true
                let previous = index > 0 ? lines[index - 1] : ""
                let twoBack = index > 1 ? lines[index - 2] : ""
                XCTAssertTrue(
                    line.contains("nonisolated")
                        || previous.contains("nonisolated")
                        || twoBack.contains("nonisolated"),
                    "NotificationClickCenter.userNotificationCenter must be nonisolated (line \(index + 1))"
                )
            }
        }
        XCTAssertTrue(sawMethod, "NotificationClickCenter must implement userNotificationCenter")
    }

    private func assertDiagnosticUIStateIsMainActor(_ source: String) {
        let lines = source.components(separatedBy: .newlines)
        for name in ["started", "menuRelay", "menuToken", "textEditing", "timeField"] {
            guard let index = lines.firstIndex(where: { line in
                line.contains("static var \(name)") || line.contains("static let \(name)")
            }) else {
                XCTFail("IssueDiagnosticLog is missing static \(name)")
                continue
            }
            let previous = index > 0 ? lines[index - 1] : ""
            XCTAssertTrue(
                lines[index].contains("@MainActor") || previous.contains("@MainActor"),
                "IssueDiagnosticLog.\(name) must be @MainActor"
            )
        }
    }

    /// The macOS 14 one-parameter `onChange(of:perform:)` form. Two-parameter
    /// `{ old, new in }` and zero-parameter `{ }` closures stay legal.
    private func assertNoDeprecatedOneArgumentOnChange(_ source: String) {
        let pattern = #"\.onChange\(of:\s*[^{]+\)\s*\{\s*(?:_[ \t]+|[A-Za-z_][A-Za-z0-9_]*[ \t]+)in\b"#
        let range = source.range(of: pattern, options: .regularExpression)
        XCTAssertNil(range, "deprecated one-argument onChange remains: \(range.map { String(source[$0]) } ?? "")")
    }

    private func assertNoRedundantPublicMemberInPublicFocusedValues(_ source: String) {
        let lines = source.components(separatedBy: .newlines)
        var inExtension = false
        var depth = 0
        var sawExtension = false
        for (index, line) in lines.enumerated() {
            if !inExtension && line.contains("public extension FocusedValues") {
                inExtension = true
                sawExtension = true
                depth = line.filter { $0 == "{" }.count - line.filter { $0 == "}" }.count
                continue
            }
            guard inExtension else { continue }
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("public var ")
                || trimmed.hasPrefix("public let ")
                || trimmed.hasPrefix("public func ")
                || trimmed.hasPrefix("public static ")
            {
                XCTFail("redundant public in public extension FocusedValues at line \(index + 1): \(trimmed)")
            }
            depth += line.filter { $0 == "{" }.count - line.filter { $0 == "}" }.count
            if depth <= 0 {
                inExtension = false
            }
        }
        XCTAssertTrue(sawExtension, "ReviewWindow must keep public extension FocusedValues")
    }

    private func focusedValuesExtensionIsPublic(_ source: String) -> Bool {
        let lines = source.components(separatedBy: .newlines)
        guard let start = lines.firstIndex(where: { $0.contains("extension FocusedValues") }) else {
            return false
        }
        let tail = lines.dropFirst(start).prefix(120)
        return tail.contains { $0.contains("public ") }
    }

    private func concatenatedUISources() throws -> String {
        var parts: [String] = []
        for name in movedUIFiles {
            parts.append(try uiText(name))
        }
        return parts.joined(separator: "\n")
    }

    private func uiText(_ name: String) throws -> String {
        try text(packageRoot.appendingPathComponent("Sources/PGS2SRTUI").appendingPathComponent(name))
    }

    private func text(_ url: URL) throws -> String {
        guard FileManager.default.fileExists(atPath: url.path) else {
            XCTFail("missing \(url.path)")
            struct Missing: Error {}
            throw Missing()
        }
        return try String(contentsOf: url, encoding: .utf8)
    }

    private func splitMacOSConditional(_ manifest: String) -> (mac: String, linux: String) {
        var mac = ""
        var linux = ""
        for part in manifest.components(separatedBy: "#if os(macOS)").dropFirst() {
            let branches = part.components(separatedBy: "#else")
            mac += branches[0]
            if branches.count > 1 {
                linux += branches[1].components(separatedBy: "#endif").first ?? ""
            }
        }
        return (mac, linux)
    }
}
