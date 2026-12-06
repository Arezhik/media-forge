import XCTest
@testable import CueFluxCore

final class MkcleanRunnerTests: XCTestCase {
    func testArgumentsAreQuietAndNeverOptimize() {
        let input = URL(fileURLWithPath: "/Movies/Show.mkv")
        let output = OptimizeTemp.url(beside: input)
        let arguments = ProcessMkcleanRunner.arguments(input: input, output: output)
        XCTAssertEqual(arguments, ["--quiet", input.path, output.path])
        XCTAssertFalse(MkcleanInvocation.containsForbiddenFlag(arguments))
        XCTAssertFalse(arguments.contains("--optimize"))
        XCTAssertFalse(arguments.contains("--optimize_nv"))
        XCTAssertTrue(OptimizeTemp.isSameFolder(output, as: input))
        XCTAssertEqual(output.lastPathComponent, ".Show.mkv.cueflux-tmp.mkv")
    }

    func testProgressParserTakesTheLatestPercent() {
        XCTAssertNil(MkcleanProgressParser.percent(in: "working"))
        XCTAssertEqual(MkcleanProgressParser.percent(in: " 12%\n41%\n"), 41)
        XCTAssertEqual(MkcleanProgressParser.percent(in: "Progress: 7%"), 7)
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
