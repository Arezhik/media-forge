import Foundation
import XCTest

/// Locks the macOS-only CueFluxUI extraction: product shape, file placement,
/// the standalone app entry point, and the strict-concurrency rules from the
/// MKVForgeUI move. The test reads sources as text so it runs on Linux, where
/// the UI target is not built.
final class CueFluxUIConcurrencyContractTests: XCTestCase {
    private var packageRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    private let uiFileNames = [
        "AppModel.swift",
        "ContentView.swift",
        "DebugLogSupport.swift",
        "OptimizeSheet.swift",
        "RecentFolders.swift",
        "ScanRow.swift",
        "SettingsView.swift",
        "UITestingLaunch.swift",
    ]

    func testPackageDeclaresMacOSOnlyCueFluxUI() throws {
        let text = try text(at: "Package.swift")
        XCTAssertTrue(text.contains("#if os(macOS)"), "CueFluxUI stays inside #if os(macOS)")
        XCTAssertTrue(text.contains("#else"), "Linux needs the empty-product branch")
        XCTAssertTrue(text.contains("let cueFluxUIProducts: [Product] = []"))
        XCTAssertTrue(text.contains("let cueFluxUITargets: [Target] = []"))
        XCTAssertTrue(text.contains("+ cueFluxUIProducts"))
        XCTAssertTrue(text.contains("+ cueFluxUITargets"))

        let macOSBranch = text.split(separator: "#else", maxSplits: 1).first.map(String.init) ?? ""
        XCTAssertTrue(macOSBranch.contains("name: \"CueFluxUI\""))
        XCTAssertTrue(macOSBranch.contains("\"CueFluxCore\""))
        XCTAssertTrue(
            macOSBranch.contains(".product(name: \"MediaCore\", package: \"MediaForge\")"),
            "CueFluxUI depends on MediaCore from MediaForge"
        )
        XCTAssertTrue(
            macOSBranch.contains(".product(name: \"MediaUI\", package: \"MediaForge\")"),
            "CueFluxUI depends on MediaUI from MediaForge"
        )
    }

    func testUISourcesLiveInCueFluxUI() throws {
        for name in uiFileNames {
            let moved = packageRoot.appendingPathComponent("Sources/CueFluxUI/\(name)")
            let old = packageRoot.appendingPathComponent("App/\(name)")
            XCTAssertTrue(
                FileManager.default.fileExists(atPath: moved.path),
                "expected \(name) under Sources/CueFluxUI"
            )
            XCTAssertFalse(
                FileManager.default.fileExists(atPath: old.path),
                "\(name) is still in the app target"
            )
        }
    }

    func testAppEntryStaysOutOfTheUILibrary() throws {
        let app = try text(at: "App/CueFluxApp.swift")
        XCTAssertTrue(app.contains("@main"), "standalone app keeps @main")
        XCTAssertTrue(app.contains("import CueFluxUI"))
        XCTAssertTrue(app.contains("class AppDelegate"), "AppDelegate stays in the app target")

        let sources = try uiSources()
        XCTAssertFalse(sources.isEmpty, "CueFluxUI has no Swift sources")
        for (name, source) in sources {
            XCTAssertFalse(source.contains("@main"), "\(name) must not declare @main")
            XCTAssertNil(appDelegateDeclaration(in: source), "\(name) must not declare AppDelegate")
            XCTAssertNil(
                nsObjectSubclassDeclaration(in: source),
                "\(name) must not declare an NSObject subclass (\(nsObjectSubclassDeclaration(in: source) ?? ""))"
            )
        }
    }

    func testProjectLinksCueFluxUIProduct() throws {
        let yml = try text(at: "App/project.yml")
        XCTAssertTrue(
            yml.contains("product: CueFluxUI"),
            "app target must link the CueFluxUI product"
        )
        XCTAssertTrue(yml.contains("package: CorePackage"))
        // Version and build stay in sync through scripts/bump-version.sh --check.
    }

    /// `UserDefaults` is not Sendable. A stored `static let defaults` fails
    /// `-strict-concurrency=complete` on macOS (`#MutableGlobalVariable`).
    /// The suite is cleared once per process through a Sendable `Void` static.
    func testUITestingLaunchDefaultsIsComputedStaticVar() throws {
        let source = try text(at: "Sources/CueFluxUI/UITestingLaunch.swift")
        XCTAssertFalse(
            source.contains("static let defaults"),
            "defaults must not be a stored UserDefaults property"
        )
        XCTAssertFalse(
            source.contains("static var defaults: UserDefaults ="),
            "defaults must not be a stored static var"
        )
        XCTAssertTrue(
            source.contains("static var defaults: UserDefaults {"),
            "defaults must be a computed static var"
        )
        XCTAssertTrue(
            source.contains("private static let resetTestingSuite: Void"),
            "the testing suite is cleared once through a Sendable Void static"
        )
        XCTAssertTrue(
            source.contains("_ = resetTestingSuite"),
            "reading defaults must run the one-time reset"
        )
        XCTAssertTrue(
            source.contains("return .standard") || source.contains("return UserDefaults.standard"),
            "an inactive launch still uses the ordinary defaults"
        )
        XCTAssertTrue(
            source.contains("removePersistentDomain(forName: suiteName)"),
            "an active launch still clears the testing suite"
        )
        XCTAssertFalse(source.contains("func makeDefaults"))
        XCTAssertFalse(source.contains("nonisolated(unsafe)"), "no nonisolated(unsafe) suppression")
        XCTAssertFalse(source.contains("@unchecked Sendable"), "no @unchecked Sendable suppression")
        XCTAssertFalse(source.contains("@preconcurrency"), "no @preconcurrency suppression")
    }

    /// `KeyPath` is not `Sendable`. `KeyPathComparator` fails
    /// `-strict-concurrency=complete` on macOS. Column sorting goes through
    /// `ScanRowComparator`, which compares the two rows directly.
    func testScanRowSortDoesNotUseKeyPathComparator() throws {
        let source = try text(at: "Sources/CueFluxUI/ScanRow.swift")
        XCTAssertFalse(
            source.contains("KeyPathComparator"),
            "KeyPath is not Sendable; ScanRow must not use KeyPathComparator"
        )
        XCTAssertTrue(
            source.contains("struct ScanRowComparator"),
            "ScanRow sorts through a Sendable ScanRowComparator"
        )
        XCTAssertTrue(
            source.contains(": SortComparator"),
            "ScanRowComparator conforms to SortComparator"
        )
        XCTAssertTrue(source.contains("Hashable"), "ScanRowComparator is Hashable for Table sortOrder")
        XCTAssertTrue(source.contains("Sendable"), "ScanRowComparator is Sendable")
        XCTAssertFalse(source.contains("nonisolated(unsafe)"), "no nonisolated(unsafe) suppression")
        XCTAssertFalse(source.contains("@unchecked Sendable"), "no @unchecked Sendable suppression")
        XCTAssertFalse(source.contains("@preconcurrency"), "no @preconcurrency suppression")

        let content = try text(at: "Sources/CueFluxUI/ContentView.swift")
        XCTAssertFalse(
            content.contains("KeyPathComparator"),
            "table columns must sort with ScanRowComparator"
        )
        XCTAssertTrue(
            content.contains("sortUsing: ScanRowComparator"),
            "column headers sort through ScanRowComparator"
        )

        let model = try text(at: "Sources/CueFluxUI/AppModel.swift")
        XCTAssertFalse(
            model.contains("KeyPathComparator"),
            "sortOrder must store ScanRowComparator"
        )
        XCTAssertTrue(
            model.contains("[ScanRowComparator]"),
            "sortOrder is an array of ScanRowComparator"
        )
    }

    /// `public init() {}` on CommandFlags suppresses the memberwise initializer
    /// that `publish()` calls as `CommandFlags(canChooseFolder:)`.
    func testCommandFlagsKeepsMemberwiseInitializer() throws {
        let source = try text(at: "Sources/CueFluxUI/AppModel.swift")
        let body = try commandFlagsBody(in: source)
        XCTAssertFalse(
            body.contains("public init()"),
            "A zero-argument public init() shadows CommandFlags(canChooseFolder:)"
        )
        let initializer = try commandFlagsInitializer(in: body)
        XCTAssertTrue(
            initializer.hasPrefix("public init(canChooseFolder:"),
            "CommandFlags needs public init(canChooseFolder: with default arguments"
        )
        let defaults = [
            "canChooseFolder: Bool = true",
            "canScan: Bool = false",
            "isScanning: Bool = false",
            "isOptimizing: Bool = false",
            "isStopping: Bool = false",
            "quitAlertVisible: Bool = false",
            "canOptimize: Bool = false",
            "canFilter: Bool = false",
            "canCopyPath: Bool = false",
            "canSelectAllOptimizable: Bool = false",
            "canDeselectAll: Bool = false",
            "canExportCSV: Bool = false",
            "checkedCount: Int = 0",
            "optimizableOnly: Bool = false",
            "recents: [RecentFolder] = []",
        ]
        for parameter in defaults {
            XCTAssertTrue(initializer.contains(parameter), "Missing default \(parameter)")
        }
    }

    func testStrictConcurrencyContract() throws {
        let sources = try uiSources()
        XCTAssertFalse(sources.isEmpty, "CueFluxUI has no Swift sources")
        var appModel = ""
        for (name, source) in sources {
            XCTAssertFalse(source.contains("MainActor.assumeIsolated"), "\(name) uses MainActor.assumeIsolated")
            XCTAssertFalse(source.contains("nonisolated(unsafe)"), "\(name) uses nonisolated(unsafe)")
            XCTAssertFalse(source.contains("@unchecked Sendable"), "\(name) uses @unchecked Sendable")
            XCTAssertFalse(source.contains("@preconcurrency"), "\(name) uses @preconcurrency")
            if name == "AppModel.swift" {
                appModel = source
            }
        }
        XCTAssertFalse(appModel.isEmpty, "AppModel.swift is not in CueFluxUI")
        if appModel.contains("deinit") {
            XCTAssertTrue(
                appModel.contains("isolated deinit"),
                "AppModel deinit must be isolated deinit"
            )
        }
    }

    private enum ContractExtractionError: Error, CustomStringConvertible {
        case missing(String)

        var description: String {
            switch self {
            case .missing(let name):
                return "Missing \(name)"
            }
        }
    }

    /// Body of `CommandFlags`, including its initializer, through the closing brace.
    private func commandFlagsBody(in source: String) throws -> String {
        guard let start = source.range(of: "public struct CommandFlags") else {
            throw ContractExtractionError.missing("CommandFlags")
        }
        var index = start.lowerBound
        var depth = 0
        var sawBrace = false
        while index < source.endIndex {
            let character = source[index]
            if character == "{" {
                depth += 1
                sawBrace = true
            } else if character == "}" {
                depth -= 1
                if sawBrace && depth == 0 {
                    let end = source.index(after: index)
                    return String(source[start.lowerBound..<end])
                }
            }
            index = source.index(after: index)
        }
        throw ContractExtractionError.missing("CommandFlags closing brace")
    }

    /// Parameter list of `public init(`, so stored-property defaults are not mistaken for init defaults.
    private func commandFlagsInitializer(in body: String) throws -> String {
        guard let start = body.range(of: "public init(") else {
            throw ContractExtractionError.missing("public init(canChooseFolder:")
        }
        var depth = 0
        var index = body.index(before: start.upperBound)
        while index < body.endIndex {
            let character = body[index]
            if character == "(" {
                depth += 1
            } else if character == ")" {
                depth -= 1
                if depth == 0 {
                    let end = body.index(after: index)
                    return String(body[start.lowerBound..<end])
                }
            }
            index = body.index(after: index)
        }
        throw ContractExtractionError.missing("CommandFlags initializer parameter list")
    }

    private func text(at relativePath: String) throws -> String {
        let url = packageRoot.appendingPathComponent(relativePath)
        return try String(contentsOf: url, encoding: .utf8)
    }

    private func uiSources() throws -> [(String, String)] {
        let directory = packageRoot.appendingPathComponent("Sources/CueFluxUI")
        guard FileManager.default.fileExists(atPath: directory.path) else {
            XCTFail("missing \(directory.path)")
            return []
        }
        let urls = try FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: nil
        )
        let swiftFiles = urls
            .filter { $0.pathExtension == "swift" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        return try swiftFiles.map { url in
            (url.lastPathComponent, try String(contentsOf: url, encoding: .utf8))
        }
    }

    private func appDelegateDeclaration(in source: String) -> String? {
        firstMatch(
            in: source,
            pattern: #"(?m)^[ \t]*(?:(?:public|open|final|private|internal|fileprivate)[ \t]+)*class[ \t]+AppDelegate\b"#
        )
    }

    /// Objective-C NSObject subclasses (including delegate adapters) clash by class name
    /// when a host embeds more than one UI library. `NSObjectProtocol` is not a subclass.
    private func nsObjectSubclassDeclaration(in source: String) -> String? {
        firstMatch(
            in: source,
            pattern: #"(?m)^[ \t]*(?:(?:public|open|final|private|internal|fileprivate)[ \t]+)*class[ \t]+\w+[ \t]*:[ \t]*[^\n{]*\bNSObject\b"#
        )
    }

    private func firstMatch(in source: String, pattern: String) -> String? {
        guard let range = source.range(of: pattern, options: .regularExpression) else {
            return nil
        }
        return String(source[range])
    }
}
