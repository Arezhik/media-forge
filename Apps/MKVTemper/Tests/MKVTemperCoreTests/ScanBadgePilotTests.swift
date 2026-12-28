import MKVTemperCore
import Testing

@Suite("ScanBadge pilot")
struct ScanBadgePilotTests {
    @Test func aCleanFileIsValid() {
        let badge = ScanBadge.classify(result: makeResult(), exitCode: 0)
        #expect(badge == .valid)
        #expect(badge.displayLabel == "Valid")
        #expect(badge.manifestStatus == "valid")
    }

    @Test func errorsWinOverWarningsAndAppearsValid() {
        let badge = ScanBadge.classify(
            result: makeResult(errorCount: 1, warningCount: 2, appearsValid: true),
            exitCode: 0
        )
        #expect(badge == .errors)
    }

    @Test func aFileThatCouldNotOpenFailed() {
        let badge = ScanBadge.classify(result: makeResult(couldNotOpen: true), exitCode: 0)
        #expect(badge == .failed)
        #expect(ScanBadge(manifestStatus: "nope") == nil)
    }

    private func makeResult(
        errorCount: Int = 0,
        warningCount: Int = 0,
        couldNotOpen: Bool = false,
        appearsValid: Bool = false
    ) -> MKValidatorResult {
        MKValidatorResult(
            exitCode: 0,
            diagnostics: [],
            tracks: [],
            creator: nil,
            filePath: nil,
            appearsValid: appearsValid,
            isWebOptimized: false,
            cuesAtFront: false,
            errorCount: errorCount,
            warningCount: warningCount,
            couldNotOpen: couldNotOpen
        )
    }
}
