import Foundation
import Testing

/// Host-embedding hooks in MKVForgeUI. Reads source text so Linux core tests stay AppKit-free.
struct EmbedContractTests {
    private static let root: URL = {
        var url = URL(fileURLWithPath: #filePath)
        for _ in 0..<5 {
            url.deleteLastPathComponent()
        }
        return url
    }()

    @Test func contentViewCanEmbedWithoutClaimingTheWindow() throws {
        let source = try text("Apps/MKVForge/Sources/MKVForgeUI/ContentView.swift")
        #expect(source.contains("isEmbedded: Bool = false"))
        #expect(source.contains("public struct MKVForgeModePicker"))
        #expect(source.contains("public struct MKVForgePrimaryAction"))
        #expect(source.contains("if isEmbedded"))
    }

    @Test func appModelExposesRunningJobAndHeaderSubtitle() throws {
        let source = try text("Apps/MKVForge/Sources/MKVForgeUI/AppModel.swift")
        #expect(source.contains("public var isJobRunning"))
        #expect(source.contains("public var embeddedHeaderSubtitle"))
    }

    private func text(_ relative: String) throws -> String {
        try String(contentsOf: Self.root.appendingPathComponent(relative), encoding: .utf8)
    }
}
