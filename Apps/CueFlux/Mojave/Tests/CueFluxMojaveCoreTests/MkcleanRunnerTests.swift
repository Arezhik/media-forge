import XCTest
@testable import CueFluxMojaveCore

final class MkcleanRunnerTests: XCTestCase {
    func testArgumentsLeaveQuietOffAndNeverOptimize() {
        let input = URL(fileURLWithPath: "/Movies/Show.mkv")
        let output = OptimizeTemp.url(beside: input)
        let command = ProcessMkcleanRunner.command(input: input, output: output)
        let arguments = command.arguments
        XCTAssertEqual(arguments, ["Show.mkv", ".Show.mkv.cueflux-tmp.mkv"])
        XCTAssertEqual(
            command.directory.standardizedFileURL.path,
            input.deletingLastPathComponent().standardizedFileURL.path
        )
        XCTAssertFalse(arguments.contains("--quiet"))
        XCTAssertFalse(MkcleanInvocation.containsForbiddenFlag(arguments))
        XCTAssertFalse(arguments.contains("--optimize"))
        XCTAssertFalse(arguments.contains("--optimize_nv"))
        XCTAssertTrue(OptimizeTemp.isSameFolder(output, as: input))
        XCTAssertEqual(output.lastPathComponent, ".Show.mkv.cueflux-tmp.mkv")
    }

    func testProgressParserReadsPassesAndOverallFraction() {
        XCTAssertNil(MkcleanProgressParser.parse(line: "working"))
        XCTAssertNil(MkcleanProgressParser.parse(line: "Optimizing..."))
        XCTAssertNil(MkcleanProgressParser.parse(line: "Remuxing..."))
        let early = MkcleanProgressParser.parse(line: "Progress 1/3:  42%")
        XCTAssertEqual(early?.pass, 1)
        XCTAssertEqual(early?.passCount, 3)
        XCTAssertEqual(early?.percent, 42)
        XCTAssertEqual(early?.fraction ?? -1, 0.42 / 3, accuracy: 0.000_000_1)
        XCTAssertEqual(early?.overallPercent, 14)
        XCTAssertEqual(early?.rowLabel, "Pass 1 of 3 · 14%")
        let endOfFirst = MkcleanProgressParser.parse(line: "Progress 1/3: 100%")
        XCTAssertEqual(endOfFirst?.overallPercent, 33)
        XCTAssertEqual(endOfFirst?.rowLabel, "Pass 1 of 3 · 33%")
        XCTAssertEqual(endOfFirst?.fraction ?? -1, 1.0 / 3.0, accuracy: 0.000_000_1)
        let halfway = MkcleanProgressParser.parse(line: "Progress 2/3:  50%")
        XCTAssertEqual(halfway?.fraction ?? -1, (1.0 + 0.5) / 3.0, accuracy: 0.000_000_1)
        XCTAssertEqual(halfway?.overallPercent, 50)
        XCTAssertEqual(halfway?.rowLabel, "Pass 2 of 3 · 50%")
        let startOfSecond = MkcleanProgressParser.parse(line: "Progress 2/3:  0%")
        XCTAssertEqual(startOfSecond?.overallPercent, 33)
        let done = MkcleanProgressParser.parse(line: "Progress 3/3: 100%")
        XCTAssertEqual(done?.percent, 100)
        XCTAssertEqual(done?.fraction ?? -1, 1, accuracy: 0.000_000_1)
        XCTAssertEqual(done?.overallPercent, 100)
        XCTAssertEqual(done?.rowLabel, "Pass 3 of 3 · 100%")
        let almostDone = MkcleanProgressParser.parse(line: "Progress 2/2:  99%")
        XCTAssertEqual(almostDone?.overallPercent, 99)
        XCTAssertNil(MkcleanProgressParser.parse(line: "Progress 1/0:  10%"))
    }

    func testProgressChunksSplitOnCarriageReturn() {
        var buffer = MkcleanProgressBuffer()
        XCTAssertEqual(buffer.append("Progress 1/2:  4"), [])
        XCTAssertEqual(buffer.remainder, "Progress 1/2:  4")
        let updates = buffer.append("2%\rProgress 1/2: 100%\r\n")
        XCTAssertEqual(updates.count, 2)
        XCTAssertEqual(updates[0].percent, 42)
        XCTAssertEqual(updates[0].pass, 1)
        XCTAssertEqual(updates[0].passCount, 2)
        XCTAssertEqual(updates[0].fraction, 0.42 / 2, accuracy: 0.000_000_1)
        XCTAssertEqual(updates[1].percent, 100)
        XCTAssertEqual(updates[1].fraction, 0.5, accuracy: 0.000_000_1)
        XCTAssertEqual(buffer.remainder, "")
        let ignored = buffer.append("Optimizing...\rRemuxing...\n")
        XCTAssertEqual(ignored, [])
    }

    func testParsedProgressReachesTheOptimizingRow() {
        guard let progress = MkcleanProgressParser.parse(line: "Progress 2/3:  50%") else {
            return XCTFail("expected a parsed progress line")
        }
        let activity = OptimizeActivity.optimizing(progress)
        guard case let .optimizing(shown?) = activity else {
            return XCTFail("expected a determinate optimizing row")
        }
        XCTAssertEqual(shown.rowLabel, "Pass 2 of 3 · 50%")
        XCTAssertEqual(shown.overallPercent, 50)
        XCTAssertEqual(shown.fraction, (1.0 + 0.5) / 3.0, accuracy: 0.000_000_1)
        XCTAssertTrue(OptimizeBars.showsDeterminateBar(.optimizing(shown)))
        XCTAssertFalse(OptimizeBars.showsDeterminateBar(.optimizing(nil)))
        XCTAssertFalse(OptimizeBars.showsDeterminateBar(.verifying))
        let window = OptimizeBars.windowFraction(completedFiles: 1, fileFraction: shown.fraction, fileCount: 4)
        XCTAssertEqual(window, (1 + shown.fraction) / 4, accuracy: 0.000_000_1)
    }

    func testBundledHelperPath() {
        let bundle = URL(fileURLWithPath: "/Apps/CueFlux.app")
        let found = MkcleanLocation.bundledPath(bundleURL: bundle) { path in
            path.hasSuffix("Contents/Helpers/mkclean")
        }
        XCTAssertEqual(found, "/Apps/CueFlux.app/Contents/Helpers/mkclean")
        let missing = MkcleanLocation.bundledPath(bundleURL: bundle) { _ in false }
        XCTAssertNil(missing)
    }
}
