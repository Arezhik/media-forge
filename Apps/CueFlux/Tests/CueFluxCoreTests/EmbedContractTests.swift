import Foundation
import Testing

/// Host-embedding hooks in CueFluxUI. Reads source text so Linux core tests stay AppKit-free.
struct EmbedContractTests {
    private static let root: URL = {
        var url = URL(fileURLWithPath: #filePath)
        for _ in 0..<5 {
            url.deleteLastPathComponent()
        }
        return url
    }()

    @Test func contentViewCanEmbedWithoutClaimingTheWindow() throws {
        let source = try text("Apps/CueFlux/Sources/CueFluxUI/ContentView.swift")
        #expect(source.contains("isEmbedded: Bool = false"))
        #expect(source.contains("public struct CueFluxToolbarActions"))
        #expect(source.contains("if isEmbedded"))
    }

    @Test func appModelExposesRunningJobAndPlainBookmarkFallback() throws {
        let source = try text("Apps/CueFlux/Sources/CueFluxUI/AppModel.swift")
        #expect(source.contains("public var isJobRunning"))
        #expect(source.contains("options: [.withSecurityScope]"))
        #expect(source.contains("options: []"))
        #expect(source.contains("resolvingBookmark data:"))
    }

    private func text(_ relative: String) throws -> String {
        try String(contentsOf: Self.root.appendingPathComponent(relative), encoding: .utf8)
    }
}
