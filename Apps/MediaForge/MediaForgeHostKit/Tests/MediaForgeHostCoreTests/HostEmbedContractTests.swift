import Foundation
import Testing

/// Source contract for embedding MKVForge and CueFlux in the MediaForge host.
/// Reads the app project, assets, workflow, and host Swift files. No AppKit.
struct HostEmbedContractTests {
    private static let root: URL = {
        var url = URL(fileURLWithPath: #filePath)
        for _ in 0..<6 {
            url.deleteLastPathComponent()
        }
        return url
    }()

    @Test func projectLinksEmbeddedPackagesAndMkclean() throws {
        let yml = try text("Apps/MediaForge/App/project.yml")
        #expect(yml.contains("MKVForgePackage:"))
        #expect(yml.contains("path: ../../MKVForge"))
        #expect(yml.contains("CueFluxPackage:"))
        #expect(yml.contains("path: ../../CueFlux"))
        #expect(yml.contains("product: MKVForgeUI"))
        #expect(yml.contains("product: CueFluxUI"))
        #expect(yml.contains("mkclean"))
        #expect(yml.contains("../../CueFlux/Vendor/mkclean-0.9.0"))
        #expect(yml.contains("link: false"))
        #expect(yml.contains("embed: true"))
        #expect(yml.contains("destination: executables"))
        #expect(yml.contains("subpath: ../Helpers"))

        let pbx = try text("Apps/MediaForge/App/MediaForge.xcodeproj/project.pbxproj")
        #expect(pbx.contains("TEMP_") == false)
        #expect(pbx.contains("MKVForgeUI"))
        #expect(pbx.contains("CueFluxUI"))
        #expect(pbx.contains("mkclean"))
    }

    @Test func sectionIconsAreOriginalImageSets() throws {
        let names = [
            "MKVForgeSectionIcon16",
            "MKVForgeSectionIcon22",
            "CueFluxSectionIcon16",
            "CueFluxSectionIcon22",
        ]
        let assets = Self.root.appendingPathComponent("Apps/MediaForge/App/Assets.xcassets")
        for name in names {
            let dir = assets.appendingPathComponent("\(name).imageset")
            #expect(FileManager.default.fileExists(atPath: dir.path))
            let json = try String(contentsOf: dir.appendingPathComponent("Contents.json"), encoding: .utf8)
            #expect(json.contains("\"template-rendering-intent\" : \"original\""))
            let pngs = try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)
                .filter { $0.pathExtension.lowercased() == "png" }
            #expect(pngs.count == 1)
        }
    }

    @Test func workflowWatchesEmbeddedAppsAndMkclean() throws {
        let workflow = try text(".github/workflows/mediaforge.yml")
        #expect(workflow.components(separatedBy: "'Apps/MKVForge/**'").count - 1 == 2)
        #expect(workflow.components(separatedBy: "'Apps/CueFlux/**'").count - 1 == 2)
        #expect(workflow.contains("Contents/Helpers/mkclean"))
        #expect(workflow.contains("lipo -archs \"$MKCLEAN\""))
    }

    @Test func hostSwiftWiresModelsSelectorHeaderSettingsAndQuitGuard() throws {
        let sources = try swiftSources(under: Self.root.appendingPathComponent("Apps/MediaForge/App"))
        let required = [
            "import MKVForgeUI",
            "import CueFluxUI",
            "MKVForgeUI.AppModel",
            "CueFluxUI.AppModel",
            "MKVForgeUI.SettingsView",
            "CueFluxUI.SettingsView",
            "selectedSubmode",
            "HostQuitGuard.shouldPromptBeforeQuit",
            "applicationShouldTerminate",
            "isEmbedded: true",
            "MKVToolsChrome.toolHeaderHeight",
            "MKVToolsChrome.windowDefaultWidth",
            "MKVToolsChrome.windowMinWidth",
            "MKVToolsChrome.selectorSegmentWidth",
            "MKVToolsChrome.mkvForgeHeaderIcon",
            "MKVToolsChrome.cueFluxHeaderIcon",
            "MKVToolsChrome.mkvForgeToolbarIcon",
            "MKVToolsChrome.cueFluxToolbarIcon",
        ]
        for snippet in required {
            if sources.contains(snippet) == false {
                Issue.record("Host app sources are missing \(snippet)")
            }
        }
        #expect(sources.components(separatedBy: "isEmbedded: true").count - 1 >= 2)
    }

    /// Xcode rejects `var name { ... }` in the host app target. Linux never compiles those files.
    @Test func hostAppComputedPropertiesHaveExplicitTypes() throws {
        let appDir = Self.root.appendingPathComponent("Apps/MediaForge/App")
        let files = try FileManager.default.contentsOfDirectory(
            at: appDir,
            includingPropertiesForKeys: nil
        )
        .filter { $0.pathExtension == "swift" }
        .sorted { $0.lastPathComponent < $1.lastPathComponent }

        var missing: [String] = []
        for file in files {
            let source = try String(contentsOf: file, encoding: .utf8)
            for name in try Self.untypedComputedPropertyNames(in: source) {
                missing.append("\(file.lastPathComponent).\(name)")
            }
        }
        if missing.isEmpty == false {
            Issue.record(
                "Host app computed properties need an explicit type: \(missing.joined(separator: ", "))"
            )
        }
        #expect(missing.isEmpty)
    }

    /// Names of computed properties written as `var name {` with no `: Type` before `{`.
    private static func untypedComputedPropertyNames(in source: String) throws -> [String] {
        let code = stripComments(source)
        let pattern = #"\bvar\s+([A-Za-z_][A-Za-z0-9_]*)\s*\{"#
        let regex = try NSRegularExpression(pattern: pattern)
        let range = NSRange(code.startIndex..<code.endIndex, in: code)
        var names: [String] = []
        regex.enumerateMatches(in: code, options: [], range: range) { match, _, _ in
            guard let match, match.numberOfRanges > 1,
                  let nameRange = Range(match.range(at: 1), in: code) else {
                return
            }
            names.append(String(code[nameRange]))
        }
        return names
    }

    private static func stripComments(_ source: String) -> String {
        var result = ""
        var index = source.startIndex
        var inBlock = false
        var inLine = false
        while index < source.endIndex {
            let next = source.index(after: index)
            let two: String? = next < source.endIndex ? String(source[index...next]) : nil
            if inLine {
                if source[index] == "\n" {
                    inLine = false
                    result.append("\n")
                }
                index = next
                continue
            }
            if inBlock {
                if two == "*/" {
                    inBlock = false
                    result.append(" ")
                    index = source.index(after: next)
                    continue
                }
                if source[index] == "\n" {
                    result.append("\n")
                }
                index = next
                continue
            }
            if two == "//" {
                inLine = true
                index = source.index(after: next)
                continue
            }
            if two == "/*" {
                inBlock = true
                index = source.index(after: next)
                continue
            }
            result.append(source[index])
            index = next
        }
        return result
    }

    private func text(_ relative: String) throws -> String {
        try String(contentsOf: Self.root.appendingPathComponent(relative), encoding: .utf8)
    }

    private func swiftSources(under directory: URL) throws -> String {
        guard let enumerator = FileManager.default.enumerator(
            at: directory,
            includingPropertiesForKeys: nil
        ) else {
            return ""
        }
        var parts: [String] = []
        for case let url as URL in enumerator {
            if url.pathExtension == "swift" {
                parts.append(try String(contentsOf: url, encoding: .utf8))
            }
        }
        return parts.joined(separator: "\n")
    }
}
