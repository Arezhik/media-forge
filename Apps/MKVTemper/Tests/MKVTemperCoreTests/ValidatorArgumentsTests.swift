import XCTest
@testable import MKVTemperCore

final class ValidatorArgumentsTests: XCTestCase {
    func testDefaultEmitsDetailsAndPutsPathLast() {
        let path = "/library/movie.mkv"
        let arguments = ValidatorArguments.build(inputPath: path)
        XCTAssertEqual(arguments, ["--details", path])
        XCTAssertEqual(arguments.last, path)
        XCTAssertEqual(ValidatorArguments.summaryFlags(for: .default), ["--details"])
        XCTAssertEqual(ValidatorOptions.default, ValidatorOptions())
    }

    func testAllFlagsEnabledKeepPathLast() {
        let path = "/library/movie.mkv"
        let options = ValidatorOptions(noWarn: true, details: true, live: true, quick: true, divx: true)
        let arguments = ValidatorArguments.build(inputPath: path, options: options)
        XCTAssertEqual(
            arguments,
            ["--no-warn", "--details", "--live", "--quick", "--divx", path]
        )
        XCTAssertEqual(arguments.last, path)
        XCTAssertEqual(
            ValidatorArguments.summaryFlags(for: options),
            ["--no-warn", "--details", "--live", "--quick", "--divx"]
        )
    }

    func testPathsWithSpacesAndUnicodeStayOneArgument() {
        let path = "/Volumes/Media Library/映画/Episode 01.mkv"
        let options = ValidatorOptions(noWarn: true, details: false, live: true, quick: false, divx: false)
        let arguments = ValidatorArguments.build(inputPath: path, options: options)
        XCTAssertEqual(arguments, ["--no-warn", "--live", path])
        XCTAssertEqual(arguments.last, path)
        XCTAssertEqual(arguments.count, 3)
        XCTAssertTrue(arguments.last?.contains(" ") == true)
        XCTAssertTrue(arguments.last?.contains("映画") == true)
        XCTAssertEqual(ValidatorArguments.summaryFlags(for: options), ["--no-warn", "--live"])
        XCTAssertFalse(ValidatorArguments.summaryFlags(for: options).contains(path))
    }
}
