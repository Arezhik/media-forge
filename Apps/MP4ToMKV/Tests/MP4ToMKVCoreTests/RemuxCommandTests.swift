import XCTest
@testable import MP4ToMKVCore

final class RemuxCommandTests: XCTestCase {
    func testArgumentsAreDashOThenAbsolutePaths() throws {
        let output = URL(fileURLWithPath: "/tmp/Movie.mkv")
        let input = URL(fileURLWithPath: "/tmp/Movie.mp4")
        let arguments = try RemuxCommand.arguments(output: output, input: input)
        XCTAssertEqual(arguments, ["-o", "/tmp/Movie.mkv", "/tmp/Movie.mp4"])
    }

    func testRelativePathIsRejected() {
        XCTAssertThrowsError(try RemuxCommand.arguments(output: "Movie.mkv", input: "/tmp/Movie.mp4")) { error in
            XCTAssertEqual(error as? RemuxCommandError, .relativePath("Movie.mkv"))
        }
        XCTAssertThrowsError(try RemuxCommand.arguments(output: "/tmp/Movie.mkv", input: "Movie.mp4"))
    }

    func testValidationAcceptsExitZeroOrOneWhenTheFileIsNotEmpty() {
        XCTAssertTrue(RemuxValidation.isAccepted(exitStatus: 0, outputByteCount: 1))
        XCTAssertTrue(RemuxValidation.isAccepted(exitStatus: 1, outputByteCount: 32))
        XCTAssertFalse(RemuxValidation.isAccepted(exitStatus: 2, outputByteCount: 32))
        XCTAssertFalse(RemuxValidation.isAccepted(exitStatus: 0, outputByteCount: 0))
        XCTAssertFalse(RemuxValidation.isAccepted(exitStatus: 1, outputByteCount: 0))
        XCTAssertFalse(RemuxValidation.isAccepted(exitStatus: 0, outputByteCount: nil))
        XCTAssertFalse(RemuxValidation.isAccepted(exitStatus: 1, outputByteCount: nil))
    }
}
