import XCTest
import PGSGen
@testable import PGSCore

#if os(macOS)
import VisionOCR
#endif

final class PGSGenTests: XCTestCase {
    func testSmokeDecodesTheDrawnLine() throws {
        let document = try PGSGen.make(PGSGenOptions(cues: 1, outputPath: "smoke.sup"))
        let decoded = try PGSDecoder().decode(document.sup)
        XCTAssertEqual(decoded.count, 1)
        let cue = try XCTUnwrap(decoded.first)
        let placed = try XCTUnwrap(document.cues.first)
        XCTAssertEqual(cue.image.videoWidth, 1920)
        XCTAssertEqual(cue.image.videoHeight, 1080)
        XCTAssertEqual(cue.image.width, placed.width)
        XCTAssertEqual(cue.image.height, placed.height)
        XCTAssertEqual(cue.image.originX, placed.originX)
        XCTAssertEqual(cue.image.originY, placed.originY)
        XCTAssertEqual(cue.image.rgba, placed.previewRGBA())
        XCTAssertEqual(cue.startPTS, 90_090)
        XCTAssertEqual(cue.endPTS, 270_270)
        XCTAssertEqual(cue.endReason, .clearingDisplaySet)
        XCTAssertFalse(cue.forced)
        XCTAssertEqual(placed.text.srtBody, "This is a test subtitle.")
        XCTAssertEqual(SRTWriter.timestamp(pts: cue.startPTS), "00:00:01,001")
        XCTAssertEqual(SRTWriter.timestamp(pts: cue.endPTS), "00:00:03,003")
        XCTAssertTrue(document.srt.hasPrefix("1\r\n00:00:01,001 --> 00:00:03,003\r\nThis is a test subtitle.\r\n"))
    }

    func testOCRFileTimesMatchTheSidecar() throws {
        let document = try PGSGen.make(PGSGenOptions(cues: 20, outputPath: "ocr.sup"))
        let decoded = try PGSDecoder().decode(document.sup)
        XCTAssertEqual(decoded.count, 20)
        let written = try SRTWriter().write(decoded.map {
            SRTCue(startPTS: $0.startPTS, endPTS: $0.endPTS, text: document.cues[decoded.firstIndex(of: $0) ?? 0].text.srtBody)
        })
        let expected = try SRTWriter().write(document.cues.map {
            SRTCue(startPTS: $0.startPTS, endPTS: $0.endPTS, text: $0.text.srtBody)
        })
        XCTAssertEqual(document.srt, expected)
        XCTAssertEqual(written, expected)
        XCTAssertEqual(document.cues[1].startPTS, PGSGenTiming.pts(frame: 96))
        for (index, cue) in document.cues.enumerated() {
            XCTAssertEqual(decoded[index].startPTS, cue.startPTS)
            XCTAssertEqual(decoded[index].endPTS, cue.endPTS)
            XCTAssertEqual(decoded[index].image.rgba, cue.previewRGBA())
            XCTAssertEqual(cue.text, PGSGenScript.builtin[index % PGSGenScript.builtin.count])
        }
    }

    func testMarginAndTopPlacement() throws {
        let margin = try PGSGen.make(PGSGenOptions(cues: 20, outputPath: "margin.sup", margin: 153))
        XCTAssertEqual(margin.cues.count, 20)
        for cue in margin.cues {
            XCTAssertEqual(cue.originY + cue.height, 1080 - 153)
            XCTAssertEqual(cue.originX, (1920 - cue.width) / 2)
        }
        let decoded = try PGSDecoder().decode(margin.sup)
        for (cue, placed) in zip(decoded, margin.cues) {
            XCTAssertEqual(cue.image.originY + cue.image.height, 1080 - 153)
            XCTAssertEqual(cue.image.originY, placed.originY)
        }

        let top = try PGSGen.make(PGSGenOptions(cues: 5, outputPath: "top.sup", position: .top))
        XCTAssertEqual(top.cues.count, 5)
        for cue in top.cues {
            XCTAssertEqual(cue.originY, 66)
            XCTAssertLessThanOrEqual(cue.originY + cue.height, 1080)
        }
    }

    func testClearFollowsShowAndDTSIsZero() throws {
        let document = try PGSGen.make(PGSGenOptions(cues: 3, outputPath: "layout.sup"))
        let sets = try SUPParser.parse(document.sup)
        XCTAssertEqual(sets.count, 6)
        let headers = try segmentHeaders(document.sup)
        XCTAssertEqual(headers.map(\.type), [
            0x16, 0x17, 0x14, 0x15, 0x80,
            0x16, 0x17, 0x80,
            0x16, 0x17, 0x14, 0x15, 0x80,
            0x16, 0x17, 0x80,
            0x16, 0x17, 0x14, 0x15, 0x80,
            0x16, 0x17, 0x80
        ])
        XCTAssertTrue(headers.allSatisfy { $0.dts == 0 && $0.magic })
        for index in 0..<3 {
            let show = sets[index * 2]
            let clear = sets[index * 2 + 1]
            XCTAssertEqual(show.pcs.state, .epochStart)
            XCTAssertEqual(clear.pcs.state, .normal)
            XCTAssertEqual(show.pcs.compositionNumber, UInt16(index * 2))
            XCTAssertEqual(clear.pcs.compositionNumber, UInt16(index * 2 + 1))
            XCTAssertEqual(show.pcs.width, 1920)
            XCTAssertEqual(show.pcs.height, 1080)
            XCTAssertEqual(show.pcs.frameRate, 0x10)
            XCTAssertEqual(show.dts, 0)
            XCTAssertEqual(clear.dts, 0)
            XCTAssertEqual(show.pcs.objects.count, 1)
            XCTAssertTrue(clear.pcs.objects.isEmpty)
            XCTAssertFalse(show.pcs.objects[0].forced)
            XCTAssertFalse(show.pcs.objects[0].cropped)
            XCTAssertEqual(show.pcs.objects[0].objectID, 0)
            XCTAssertEqual(show.objects.count, 1)
            XCTAssertEqual(show.objects[0].indices, document.cues[index].indices)
            XCTAssertEqual(show.windows.count, 1)
            XCTAssertEqual(clear.windows.count, 1)
            XCTAssertEqual(show.windows[0].x, document.cues[index].originX)
            XCTAssertEqual(show.windows[0].y, document.cues[index].originY)
            XCTAssertEqual(show.windows[0].width, document.cues[index].width)
            XCTAssertEqual(show.windows[0].height, document.cues[index].height)
            XCTAssertEqual(clear.windows[0].x, show.windows[0].x)
            XCTAssertEqual(clear.windows[0].y, show.windows[0].y)
            XCTAssertEqual(clear.windows[0].width, show.windows[0].width)
            XCTAssertEqual(clear.windows[0].height, show.windows[0].height)
            XCTAssertEqual(show.palettes.first?.entries.count, 16)
            XCTAssertEqual(show.palettes.first?.entries.first?.y, 16)
            XCTAssertEqual(show.palettes.first?.entries.first?.a, 0)
            XCTAssertEqual(show.palettes.first?.entries[14].y, 235)
            XCTAssertEqual(show.palettes.first?.entries[14].a, 255)
        }
        let ods = headers.first { $0.type == 0x15 }
        XCTAssertEqual(ods?.payload[3], 0xC0)
    }

    func testSameFlagsWriteTheSameBytes() throws {
        let first = try PGSGen.make(PGSGenOptions(cues: 20, outputPath: "ocr.sup", seed: 0))
        let second = try PGSGen.make(PGSGenOptions(cues: 20, outputPath: "ocr.sup", seed: 0))
        XCTAssertEqual(first.sup, second.sup)
        XCTAssertEqual(first.srt, second.srt)

        let seeded = PGSGenOptions(cues: 20, outputPath: "ocr.sup", seed: 99)
        let shuffled = try PGSGen.make(seeded)
        let again = try PGSGen.make(seeded)
        XCTAssertEqual(shuffled.sup, again.sup)
        XCTAssertEqual(shuffled.srt, again.srt)
        XCTAssertNotEqual(shuffled.cues.map(\.text), first.cues.map(\.text))
    }

    func testBuiltinHeightsAndTwoLineSRT() throws {
        let count = PGSGenScript.builtin.count
        XCTAssertGreaterThanOrEqual(count, 30)
        let document = try PGSGen.make(PGSGenOptions(cues: count, outputPath: "builtin.sup"))
        var sawTwoLines = false
        for (cue, text) in zip(document.cues, PGSGenScript.builtin) {
            XCTAssertEqual(cue.text, text)
            if text.lines.count == 1 {
                XCTAssertTrue((48...62).contains(cue.height), "\(text.srtBody) is \(cue.height) px tall")
            } else {
                sawTwoLines = true
                XCTAssertTrue((122...150).contains(cue.height), "\(text.srtBody) is \(cue.height) px tall")
                XCTAssertTrue(document.srt.contains(text.lines[0] + "\r\n" + text.lines[1]))
            }
            XCTAssertLessThanOrEqual(cue.width, 1_200)
        }
        XCTAssertTrue(sawTwoLines)
    }

    func testUsageErrorsDoNotWriteFiles() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let output = directory.appendingPathComponent("out.sup").path
        let sidecar = directory.appendingPathComponent("out.srt").path

        XCTAssertEqual(try exitCode(PGSGenCommand.parse(["pgsgen", "--output", output])), 2)
        XCTAssertEqual(try exitCode(PGSGenCommand.parse(["pgsgen", "--cues", "1"])), 2)
        XCTAssertEqual(try exitCode(PGSGenCommand.parse(["pgsgen", "--cues", "0", "--output", output])), 2)
        XCTAssertEqual(try exitCode(PGSGenCommand.parse(["pgsgen", "--cues", "1", "--output", output, "--hold", "23"])), 2)
        XCTAssertEqual(try exitCode(PGSGenCommand.parse(["pgsgen", "--cues", "1", "--output", output, "--gap", "-1"])), 2)
        XCTAssertEqual(try exitCode(PGSGenCommand.parse(["pgsgen", "--cues", "1", "--output", output, "--margin", "-1"])), 2)
        XCTAssertEqual(try exitCode(PGSGenCommand.parse(["pgsgen", "--cues", "1", "--output", output, "--position", "middle"])), 2)
        XCTAssertFalse(FileManager.default.fileExists(atPath: output))
        XCTAssertFalse(FileManager.default.fileExists(atPath: sidecar))

        let lines = directory.appendingPathComponent("lines.txt")
        try Data("Hello\n\ncafé\n".utf8).write(to: lines)
        let options = PGSGenOptions(cues: 2, outputPath: output, linesPath: lines.path)
        XCTAssertThrowsError(try PGSGen.write(options)) { error in
            guard case let PGSGenError.usage(message) = error else {
                return XCTFail("unexpected \(error)")
            }
            XCTAssertTrue(message.contains("Line 3"))
            XCTAssertEqual((error as? PGSGenError)?.exitCode, 2)
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: output))
        XCTAssertFalse(FileManager.default.fileExists(atPath: sidecar))

        let wide = directory.appendingPathComponent("wide.txt")
        try Data(String(repeating: "W", count: 40).utf8).write(to: wide)
        XCTAssertThrowsError(try PGSGen.write(PGSGenOptions(cues: 1, outputPath: output, linesPath: wide.path))) { error in
            guard case let PGSGenError.usage(message) = error else {
                return XCTFail("unexpected \(error)")
            }
            XCTAssertTrue(message.contains("1,200"))
            XCTAssertEqual((error as? PGSGenError)?.exitCode, 2)
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: output))
        XCTAssertFalse(FileManager.default.fileExists(atPath: sidecar))
    }

    func testWriteOverwritesSupAndSRT() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let output = directory.appendingPathComponent("clip.sup").path
        try PGSGen.write(PGSGenOptions(cues: 1, outputPath: output))
        let first = try Data(contentsOf: URL(fileURLWithPath: output))
        try PGSGen.write(PGSGenOptions(cues: 2, outputPath: output))
        let second = try Data(contentsOf: URL(fileURLWithPath: output))
        XCTAssertNotEqual(first, second)
        let sidecar = PGSGenScript.sidecarSRTPath(for: output)
        let srt = try String(contentsOf: URL(fileURLWithPath: sidecar), encoding: .utf8)
        XCTAssertTrue(srt.hasPrefix("1\r\n"))
        XCTAssertTrue(srt.contains("\r\n2\r\n"))
        XCTAssertEqual(try PGSGen.make(PGSGenOptions(cues: 2, outputPath: output)).sup, second)
    }

    func testLinesFileAndSidecarPath() throws {
        let parsed = try PGSGenScript.parse(
            """
            This is a test subtitle.

            The quick brown fox jumps.

            Hello, world.

            This is the first line.
            This is the second line.
            """
        )
        XCTAssertEqual(parsed.count, 4)
        XCTAssertEqual(parsed[3].lines, ["This is the first line.", "This is the second line."])
        XCTAssertEqual(PGSGenScript.sidecarSRTPath(for: "Fixtures/ocr.sup"), "Fixtures/ocr.srt")
        XCTAssertEqual(PGSGenScript.sidecarSRTPath(for: "Fixtures/ocr"), "Fixtures/ocr.srt")

        guard case let .generate(options) = try PGSGenCommand.parse(["pgsgen", "--cues", "4", "--output", "out.sup", "--lines", "lines.txt"]) else {
            return XCTFail("expected generate")
        }
        XCTAssertEqual(options.cues, 4)
        XCTAssertEqual(options.linesPath, "lines.txt")
        XCTAssertEqual(try PGSGenCommand.parse(["pgsgen", "--help"]), .help)
    }

    /// Local check for an 800-cue movie. Linux CI exceeded the ~5 s decode budget, so this
    /// stays out of the default suite. Run it with `PGSGEN_MOVIE=1`.
    func testMovieLengthDecodes() throws {
        guard ProcessInfo.processInfo.environment["PGSGEN_MOVIE"] == "1" else {
            throw XCTSkip("800-cue movie decode is a local test. Set PGSGEN_MOVIE=1 to run it.")
        }
        let document = try PGSGen.make(PGSGenOptions(cues: 800, outputPath: "movie.sup"))
        let decoded = try PGSDecoder().decode(document.sup)
        XCTAssertEqual(decoded.count, 800)
        XCTAssertEqual(decoded[0].startPTS, document.cues[0].startPTS)
        XCTAssertEqual(decoded[799].endPTS, document.cues[799].endPTS)
        XCTAssertLessThan(decoded[0].startPTS, decoded[799].startPTS)
    }

    #if os(macOS)
    func testOCRMatchesTheSRTWithinTwoPercent() async throws {
        let document = try PGSGen.make(PGSGenOptions(cues: 20, outputPath: "ocr.sup"))
        let decoded = try PGSDecoder().decode(document.sup)
        let recognizer = VisionOCR()
        var characters = 0
        var errors = 0
        for (cue, placed) in zip(decoded, document.cues) {
            let result = try await recognizer.recognize(image: cue.image, languages: ["en-US"])
            let expected = normalizeOCR(placed.text.srtBody)
            let actual = normalizeOCR(result.text)
            characters += expected.count
            errors += editDistance(actual, expected)
        }
        XCTAssertGreaterThan(characters, 0)
        XCTAssertLessThanOrEqual(Double(errors) / Double(characters), 0.02)
    }
    #endif
}

private struct SegmentHeader {
    var magic: Bool
    var type: UInt8
    var pts: UInt32
    var dts: UInt32
    var payload: [UInt8]
}

private func segmentHeaders(_ data: Data) throws -> [SegmentHeader] {
    let bytes = [UInt8](data)
    var offset = 0
    var headers: [SegmentHeader] = []
    while offset + 13 <= bytes.count {
        let magic = bytes[offset] == 0x50 && bytes[offset + 1] == 0x47
        func word(_ start: Int) -> UInt32 {
            (UInt32(bytes[start]) << 24)
                | (UInt32(bytes[start + 1]) << 16)
                | (UInt32(bytes[start + 2]) << 8)
                | UInt32(bytes[start + 3])
        }
        let size = (Int(bytes[offset + 11]) << 8) | Int(bytes[offset + 12])
        let end = offset + 13 + size
        if end > bytes.count {
            throw PGSGenError.generation("truncated segment")
        }
        headers.append(SegmentHeader(
            magic: magic,
            type: bytes[offset + 10],
            pts: word(offset + 2),
            dts: word(offset + 6),
            payload: Array(bytes[(offset + 13)..<end])
        ))
        offset = end
    }
    if offset != bytes.count {
        throw PGSGenError.generation("trailing bytes")
    }
    return headers
}

private func exitCode<T>(_ body: @autoclosure () throws -> T) -> Int32? {
    do {
        _ = try body()
        return 0
    } catch let error as PGSGenError {
        return error.exitCode
    } catch {
        return nil
    }
}

private func temporaryDirectory() throws -> URL {
    let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("pgsgen-tests-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

#if os(macOS)
private func normalizeOCR(_ text: String) -> String {
    text.replacingOccurrences(of: "\r\n", with: "\n")
        .replacingOccurrences(of: "\n", with: " ")
        .split(separator: " ")
        .joined(separator: " ")
}

private func editDistance(_ left: String, _ right: String) -> Int {
    let a = Array(left)
    let b = Array(right)
    var row = Array(0...b.count)
    for (i, leftChar) in a.enumerated() {
        var next = [i + 1]
        next.reserveCapacity(b.count + 1)
        for (j, rightChar) in b.enumerated() {
            let cost = leftChar == rightChar ? 0 : 1
            next.append(min(next[j] + 1, row[j + 1] + 1, row[j] + cost))
        }
        row = next
    }
    return row[b.count]
}
#endif
