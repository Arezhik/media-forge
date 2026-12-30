import Foundation
import MediaForgeHostCore
import Testing
#if canImport(AppKit)
import AppKit
#endif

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

    @Test func selectorSegmentSpecsAreOneIconAndOneTitleInOrder() {
        let segments = MKVToolsSelectorSpec.segments
        #expect(segments.count == MKVToolsSubmode.allCases.count)
        #expect(segments.map(\.mode) == Array(MKVToolsSubmode.allCases))
        #expect(segments.map(\.title) == MKVToolsSubmode.allCases.map(\.title))
        #expect(segments.map(\.iconName) == [
            MKVToolsChrome.mkvForgeToolbarIcon,
            MKVToolsChrome.cueFluxToolbarIcon,
        ])
        var seenTitles: Set<String> = []
        var seenIcons: Set<String> = []
        for segment in segments {
            #expect(segment.title.isEmpty == false)
            #expect(segment.iconName.isEmpty == false)
            #expect(seenTitles.insert(segment.title).inserted)
            #expect(seenIcons.insert(segment.iconName).inserted)
        }
    }

    /// Segmented controls flatten an HStack of icon plus title into extra segments.
    /// Each mode must be one Label: one image, one title, tagged with that mode.
    @Test func mkvToolsSelectorUsesOneLabelPerSegment() throws {
        let source = try text("Apps/MediaForge/App/MKVToolsDetailView.swift")
        let selector = try Self.typeBody(named: "MKVToolsSelector", in: source)

        if selector.contains("HStack") || selector.contains("SectionIcon") {
            Issue.record(
                "MKVToolsSelector still builds a segment from separate icon and title views. macOS shows those as extra segments."
            )
        }
        #expect(selector.contains("HStack") == false)
        #expect(selector.contains("SectionIcon") == false)
        #expect(selector.contains("ForEach(MKVToolsSubmode.allCases)"))
        #expect(selector.contains("Label {"))
        #expect(selector.contains("Text(mode.title)"))
        #expect(selector.contains("Image(nsImage:"))
        #expect(selector.contains("MKVToolsToolbarIcon"))
        #expect(selector.contains("MKVToolsSelectorSpec"))
        #expect(selector.contains(".tag(mode)"))
        #expect(selector.contains(".pickerStyle(.segmented)"))
        #expect(selector.contains(".labelsHidden()"))
        #expect(selector.contains(".accessibilityLabel(\"MKV Tools\")"))
        #expect(selector.contains(".frame(width: MKVToolsChrome.selectorSegmentWidth * 2)"))

        guard let labelRange = selector.range(of: "Label {"),
              let imageRange = selector.range(of: "Image(nsImage:"),
              let titleRange = selector.range(of: "Text(mode.title)"),
              let tagRange = selector.range(of: ".tag(mode)") else {
            Issue.record("MKVToolsSelector is missing a single Label, its image, its title, or .tag(mode)")
            #expect(Bool(false))
            return
        }
        #expect(labelRange.lowerBound < titleRange.lowerBound)
        #expect(titleRange.lowerBound < imageRange.lowerBound)
        #expect(imageRange.lowerBound < tagRange.lowerBound)
        #expect(selector.components(separatedBy: "Label {").count - 1 == 1)
        #expect(selector.components(separatedBy: "Image(nsImage:").count - 1 == 1)
        #expect(selector.components(separatedBy: "Text(mode.title)").count - 1 == 1)

        let detail = try Self.typeBody(named: "MKVToolsDetailView", in: source)
        #expect(detail.contains("SectionIcon("))
        let icon = try Self.typeBody(named: "SectionIcon", in: source)
        #expect(icon.contains("Image(name)"))
        #expect(icon.contains(".resizable()"))
        #expect(icon.contains(".interpolation(.high)"))
        #expect(icon.contains(".clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))"))
        #expect(icon.contains(".accessibilityHidden(true)"))

        let hostRoot = Self.root.appendingPathComponent(
            "Apps/MediaForge/MediaForgeHostKit/Sources/MediaForgeHostCore"
        )
        let host = try swiftSources(under: hostRoot)
        #expect(host.contains("struct MKVToolsSelectorSegment"))
        #expect(host.contains("enum MKVToolsSelectorSpec"))
        #expect(host.contains("static var segments: [MKVToolsSelectorSegment]"))
        #expect(host.contains("func iconName(for mode: MKVToolsSubmode) -> String"))
        #expect(host.contains("MKVToolsChrome.mkvForgeToolbarIcon"))
        #expect(host.contains("MKVToolsChrome.cueFluxToolbarIcon"))
        #expect(host.contains("#if canImport(AppKit)"))
        #expect(host.contains("enum MKVToolsToolbarIcon"))
        #expect(host.contains("NSImage(size:"))
        #expect(host.contains("isTemplate = false"))
    }

    /// A toolbar Label defaults to icon-only. The segment Label or the Picker must request title and icon.
    @Test func mkvToolsSelectorShowsTitleAndIcon() throws {
        let source = try text("Apps/MediaForge/App/MKVToolsDetailView.swift")
        let selector = try Self.typeBody(named: "MKVToolsSelector", in: source)
        let style = ".labelStyle(.titleAndIcon)"
        if selector.contains(style) == false {
            Issue.record(
                "MKVToolsSelector does not apply .labelStyle(.titleAndIcon). macOS shows a toolbar Label as icon-only."
            )
        }
        #expect(selector.contains(style))
        #expect(selector.contains("Label {"))
        #expect(selector.contains("Picker("))
        #expect(selector.contains("Text(mode.title)"))
        #expect(selector.components(separatedBy: style).count - 1 == 1)

        guard let styleRange = selector.range(of: style) else {
            #expect(Bool(false))
            return
        }
        let labelBeforeStyle = selector.range(of: "Label {").map { $0.lowerBound < styleRange.lowerBound } ?? false
        let pickerBeforeStyle = selector.range(of: "Picker(").map { $0.lowerBound < styleRange.lowerBound } ?? false
        #expect(labelBeforeStyle || pickerBeforeStyle)
    }

#if canImport(AppKit)
    /// Rounded toolbar art is a bitmap at the requested point size, not a template.
    @Test
    @MainActor
    func roundedToolbarIconUsesRequestedPointSize() {
        let source = NSImage(size: NSSize(width: 64, height: 40), flipped: false) { rect in
            NSColor(srgbRed: 1, green: 0, blue: 0, alpha: 1).setFill()
            rect.fill()
            return true
        }
        let rendered = MKVToolsToolbarIcon.roundedImage(
            source,
            pointSize: MKVToolsChrome.toolbarIconPointSize,
            cornerRadius: MKVToolsChrome.toolbarIconCornerRadius
        )
        #expect(Double(rendered.size.width) == MKVToolsChrome.toolbarIconPointSize)
        #expect(Double(rendered.size.height) == MKVToolsChrome.toolbarIconPointSize)
        #expect(rendered.isTemplate == false)

        guard let tiff = rendered.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff) else {
            Issue.record("Rounded toolbar icon did not draw a bitmap")
            return
        }
        let width = rep.pixelsWide
        let height = rep.pixelsHigh
        #expect(width > 0)
        #expect(height > 0)
        let center = rep.colorAt(x: width / 2, y: height / 2)?.usingColorSpace(.sRGB)
        let corner = rep.colorAt(x: 0, y: 0)?.usingColorSpace(.sRGB)
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        var alpha: CGFloat = 0
        center?.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        #expect(Double(red) > 0.9)
        #expect(Double(alpha) > 0.9)
        var cornerAlpha: CGFloat = 1
        corner?.getRed(nil, green: nil, blue: nil, alpha: &cornerAlpha)
        #expect(Double(cornerAlpha) < 0.1)
    }
#endif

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

    /// Brace-matched body of `struct Name`, including the declaration line.
    private static func typeBody(named name: String, in source: String) throws -> String {
        let marker = "struct \(name)"
        guard let start = source.range(of: marker),
              let open = source[start.upperBound...].firstIndex(of: "{") else {
            throw MissingType(name: name)
        }
        var depth = 0
        var index = open
        while index < source.endIndex {
            let character = source[index]
            if character == "{" {
                depth += 1
            } else if character == "}" {
                depth -= 1
                if depth == 0 {
                    return String(source[start.lowerBound...index])
                }
            }
            index = source.index(after: index)
        }
        throw MissingType(name: name)
    }

    private struct MissingType: Error, CustomStringConvertible {
        var name: String

        var description: String {
            "Missing struct \(name)"
        }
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
