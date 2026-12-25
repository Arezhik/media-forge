import Foundation
import XCTest
@testable import MP4ToMKVCore

final class C608SubtitleSupportTests: XCTestCase {
    func testProbeArgumentsSelectSubtitleStreamsAsJSON() {
        XCTAssertEqual(
            C608SubtitleProbe.arguments(inputPath: "/tmp/Movie.m4v"),
            [
                "-v", "error",
                "-select_streams", "s",
                "-show_entries", "stream=codec_tag_string:stream_tags=language,title",
                "-of", "json",
                "/tmp/Movie.m4v"
            ]
        )
    }

    func testProbeReturnsOnlyC608WithSubtitleOrderAndMetadata() throws {
        let data = Data("""
        {"streams":[
          {"codec_tag_string":"tx3g","tags":{"language":"eng"}},
          {"codec_tag_string":"c608","tags":{"language":"spa","title":"Spanish CC"}},
          {"codec_tag_string":"c608"}
        ]}
        """.utf8)

        XCTAssertEqual(
            try C608SubtitleProbe.tracks(from: data),
            [
                C608SubtitleTrack(subtitleIndex: 1, language: "spa", title: "Spanish CC"),
                C608SubtitleTrack(subtitleIndex: 2)
            ]
        )
    }

    func testExtractionArgumentsMapOneSubtitleAndCarryMetadata() {
        XCTAssertEqual(
            C608SubtitleExtraction.arguments(
                inputPath: "/tmp/Movie.mp4",
                track: C608SubtitleTrack(subtitleIndex: 2, language: "eng", title: "English CC"),
                outputPath: "/tmp/output.srt"
            ),
            [
                "-nostdin", "-hide_banner", "-loglevel", "error", "-y",
                "-i", "/tmp/Movie.mp4",
                "-map", "0:s:2",
                "-c:s", "srt",
                "-f", "srt",
                "-metadata:s:s:0", "language=eng",
                "-metadata:s:s:0", "title=English CC",
                "/tmp/output.srt"
            ]
        )
    }
}
