import XCTest
@testable import MP4ToMKVCore

final class RemuxCommandTests: XCTestCase {
    func testArgumentsAreDashOThenAbsolutePaths() throws {
        let output = URL(fileURLWithPath: "/tmp/Movie.mkv")
        let input = URL(fileURLWithPath: "/tmp/Movie.mp4")
        let arguments = try RemuxCommand.arguments(output: output, input: input)
        XCTAssertEqual(arguments, ["-o", "/tmp/Movie.mkv", "/tmp/Movie.mp4"])
    }

    func testSubtitleInputsIncludeTheirMetadata() throws {
        let arguments = try RemuxCommand.arguments(
            output: "/tmp/Movie.mkv",
            input: "/tmp/Movie.mp4",
            subtitleInputs: [
                RemuxSubtitleInput(
                    url: URL(fileURLWithPath: "/tmp/Movie.eng.srt"),
                    language: "eng"
                ),
                RemuxSubtitleInput(
                    url: URL(fileURLWithPath: "/tmp/closed-captions.srt"),
                    language: "spa",
                    title: "Spanish CC"
                )
            ]
        )
        XCTAssertEqual(
            arguments,
            [
                "-o", "/tmp/Movie.mkv", "/tmp/Movie.mp4",
                "--language", "0:eng", "/tmp/Movie.eng.srt",
                "--language", "0:spa", "--track-name", "0:Spanish CC", "/tmp/closed-captions.srt"
            ]
        )
    }

    func testRelativePathIsRejected() {
        XCTAssertThrowsError(try RemuxCommand.arguments(output: "Movie.mkv", input: "/tmp/Movie.mp4")) { error in
            XCTAssertEqual(error as? RemuxCommandError, .relativePath("Movie.mkv"))
        }
        XCTAssertThrowsError(try RemuxCommand.arguments(output: "/tmp/Movie.mkv", input: "Movie.mp4"))
        XCTAssertThrowsError(
            try RemuxCommand.arguments(
                output: "/tmp/Movie.mkv",
                input: "/tmp/Movie.mp4",
                subtitleInputs: [RemuxSubtitleInput(url: URL(fileURLWithPath: "Movie.srt"))]
            )
        )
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
