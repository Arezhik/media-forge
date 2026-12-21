import XCTest
@testable import MKVTemperCore

final class ScanBadgeTests: XCTestCase {
    func testValidFileHasNoErrorsOrWarnings() {
        let parsed = MKValidatorParser.parse(
            stdout: "the file appears to be valid\n",
            stderr: "",
            exitCode: 0
        )
        XCTAssertEqual(parsed.errorCount, 0)
        XCTAssertEqual(parsed.warningCount, 0)
        XCTAssertTrue(parsed.appearsValid)
        XCTAssertEqual(ScanBadge.classify(result: parsed, exitCode: 0), .valid)
        XCTAssertEqual(ScanBadge.valid.displayLabel, "Valid")
    }

    func testERR005WithAppearsValidBannerAndExitZeroIsErrors() {
        let stdout = """
        file "/tmp/library/movie.mkv"
        the file appears to be valid
        """
        let stderr = "ERR005: cue data is not at the front of the file\n"
        let parsed = MKValidatorParser.parse(stdout: stdout, stderr: stderr, exitCode: 0)
        XCTAssertTrue(parsed.appearsValid)
        XCTAssertEqual(parsed.errorCount, 1)
        XCTAssertEqual(parsed.exitCode, 0)
        XCTAssertEqual(parsed.diagnostics.first?.code, "ERR005")
        XCTAssertEqual(ScanBadge.classify(result: parsed, exitCode: parsed.exitCode), .errors)
        XCTAssertEqual(ScanBadge.errors.displayLabel, "Errors")

        let flagged = makeResult(appearsValid: true, errorCount: 1, warningCount: 4, exitCode: 0)
        let hidden = makeResult(appearsValid: false, errorCount: 1, warningCount: 4, exitCode: 0)
        XCTAssertEqual(ScanBadge.classify(result: flagged, exitCode: 0), .errors)
        XCTAssertEqual(ScanBadge.classify(result: hidden, exitCode: 0), .errors)
    }

    func testWarningsOnlyIsWarningsEvenWhenBannerSaysValid() {
        let parsed = MKValidatorParser.parse(
            stdout: "the file appears to be valid\n",
            stderr: "WRN801: The segment has no SeekHead section\n",
            exitCode: 0
        )
        XCTAssertTrue(parsed.appearsValid)
        XCTAssertEqual(parsed.errorCount, 0)
        XCTAssertGreaterThan(parsed.warningCount, 0)
        XCTAssertEqual(ScanBadge.classify(result: parsed, exitCode: 0), .warnings)
        XCTAssertEqual(ScanBadge.warnings.displayLabel, "Warnings")
    }

    func testExitMinusTwoOrCouldNotOpenIsFailed() {
        let exitFailure = MKValidatorParser.parse(stdout: "", stderr: "", exitCode: -2)
        XCTAssertFalse(exitFailure.couldNotOpen)
        XCTAssertEqual(exitFailure.exitCode, -2)
        XCTAssertEqual(ScanBadge.classify(result: exitFailure, exitCode: exitFailure.exitCode), .failed)

        let unreadable = MKValidatorParser.parse(
            stdout: "the file appears to be valid\n",
            stderr: "Could not open file \"/tmp/truncated.mkv\"\nERR005: truncated\n",
            exitCode: 0
        )
        XCTAssertTrue(unreadable.couldNotOpen)
        XCTAssertGreaterThan(unreadable.errorCount, 0)
        XCTAssertEqual(ScanBadge.classify(result: unreadable, exitCode: 0), .failed)

        let parameter = makeResult(appearsValid: true, errorCount: 0, warningCount: 0, exitCode: 0)
        XCTAssertEqual(ScanBadge.classify(result: parameter, exitCode: -2), .failed)
        XCTAssertEqual(ScanBadge.failed.displayLabel, "Failed")
    }

    func testBadgeRoundTripsThroughScanStatusAndManifestString() {
        let badges: [ScanBadge] = [.valid, .warnings, .errors, .failed]
        let labels = ["Valid", "Warnings", "Errors", "Failed"]
        for (badge, label) in zip(badges, labels) {
            XCTAssertEqual(badge.displayLabel, label)
            XCTAssertEqual(ScanBadge(scanStatus: badge.scanStatus), badge)
            XCTAssertEqual(badge.manifestStatus, badge.scanStatus.rawValue)
            XCTAssertEqual(ScanBadge(manifestStatus: badge.manifestStatus), badge)
        }
        XCTAssertNil(ScanBadge(manifestStatus: "ok"))
        XCTAssertNil(ScanBadge(manifestStatus: "needs-repair"))
    }

    private func makeResult(
        appearsValid: Bool,
        errorCount: Int,
        warningCount: Int,
        exitCode: Int32,
        couldNotOpen: Bool = false
    ) -> MKValidatorResult {
        MKValidatorResult(
            exitCode: exitCode,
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
