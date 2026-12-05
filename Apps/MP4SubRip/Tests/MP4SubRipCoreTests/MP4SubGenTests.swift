import Foundation
import MediaCore
import XCTest
@testable import MP4SubRipCore

final class MP4SubGenTests: XCTestCase {
    func testHelp() throws {
        let invocation = try MP4SubGenCommand.parse(["mp4subgen", "--help"])
        guard case .help = invocation else {
            return XCTFail("expected help")
        }
        XCTAssertTrue(MP4SubGenCommand.helpText.contains("mp4subgen <tx3g|c608>"))
        XCTAssertTrue(MP4SubGenCommand.helpText.contains("c708 is not supported"))
        XCTAssertTrue(MP4SubGenCommand.helpText.contains("--srt"))
    }

    func testRejectsC708WithoutGenerating() {
        XCTAssertThrowsError(try MP4SubGenCommand.parse(["mp4subgen", "c708", "-o", "out.mp4"])) { error in
            guard case let MP4SubGenError.usage(message) = error else {
                return XCTFail("expected usage, got \(error)")
            }
            XCTAssertTrue(message.contains("c708"))
            XCTAssertEqual((error as? MP4SubGenError)?.exitCode, 2)
        }
    }

    func testRejectsUnknownType() {
        assertUsage(["mp4subgen", "pgs", "-o", "out.mp4"], containing: "tx3g or c608")
    }

    func testRequiresOutput() {
        assertUsage(["mp4subgen", "tx3g"], containing: "-o is required")
    }

    func testRequiresType() {
        assertUsage(["mp4subgen", "-o", "out.mp4"], containing: "Type is required")
    }

    func testRejectsBadDuration() {
        assertUsage(["mp4subgen", "tx3g", "-o", "out.mp4", "--duration", "0"], containing: "--duration")
        assertUsage(["mp4subgen", "tx3g", "-o", "out.mp4", "--duration", "-3"], containing: "--duration")
        assertUsage(["mp4subgen", "tx3g", "-o", "out.mp4", "--duration"], containing: "--duration needs a value")
    }

    func testRejectsWrongExtension() {
        assertUsage(
            ["mp4subgen", "c608", "-o", "out.mp4"],
            containing: "Discrete c608 in an MP4 is not supported"
        )
        assertUsage(["mp4subgen", "tx3g", "-o", "out.mov"], containing: ".mp4")
    }

    func testBuiltinCuesAreMultiLine() throws {
        let options = try generate(["mp4subgen", "tx3g", "-o", "out.mp4"])
        XCTAssertGreaterThanOrEqual(options.cues.count, 2)
        XCTAssertTrue(options.cues.allSatisfy { $0.lines.count >= 2 })
        XCTAssertEqual(options.holdSeconds, 2)
        XCTAssertFalse(options.writeExpectedSRT)
        XCTAssertEqual(options.format, .tx3g)
    }

    func testTextSplitsLinesAndCues() throws {
        let options = try generate([
            "mp4subgen", "c608", "-o", "out.mov", "--duration", "1", "--srt",
            "--text", "Alpha line.\nSecond line.\n\nBeta line.\nAnother line."
        ])
        XCTAssertEqual(options.cues, [
            MP4SubGenCue(lines: ["Alpha line.", "Second line."]),
            MP4SubGenCue(lines: ["Beta line.", "Another line."])
        ])
        XCTAssertEqual(options.holdSeconds, 1)
        XCTAssertTrue(options.writeExpectedSRT)
        XCTAssertEqual(options.format, .c608)
    }

    func testTextBackslashNSplitsTheSameWay() throws {
        let escaped = "Alpha line.\\nSecond line.\\n\\nBeta line.\\nAnother line."
        let options = try generate(["mp4subgen", "tx3g", "-o", "out.mp4", "--text", escaped])
        XCTAssertEqual(options.cues.count, 2)
        XCTAssertEqual(options.cues[0].lines, ["Alpha line.", "Second line."])
        XCTAssertEqual(options.cues[1].lines, ["Beta line.", "Another line."])
    }

    func testRejectsOneLineCue() {
        assertUsage(
            ["mp4subgen", "tx3g", "-o", "out.mp4", "--text", "Only one line"],
            containing: "at least two lines"
        )
    }

    func testFlagsCanFollowOrPrecedeTheType() throws {
        let options = try generate(["mp4subgen", "-o", "Clip.MP4", "--duration", "4", "TX3G"])
        XCTAssertEqual(options.format, .tx3g)
        XCTAssertEqual(options.outputPath, "Clip.MP4")
        XCTAssertEqual(options.holdSeconds, 4)
    }

    func testSRTCarriesEveryLine() {
        let cues = [
            MP4SubGenCue(lines: ["Alpha line.", "Second line."]),
            MP4SubGenCue(lines: ["Beta line.", "Another line."])
        ]
        let text = MP4SubGenSRT.render(cues: cues, holdSeconds: 1)
        let parsed = try? SRTDocument.parse(text)
        XCTAssertEqual(parsed?.map(\.text), [
            "Alpha line.\nSecond line.",
            "Beta line.\nAnother line."
        ])
        XCTAssertEqual(parsed?.map(\.startMilliseconds), [0, 1000])
        XCTAssertEqual(parsed?.map(\.endMilliseconds), [1000, 2000])
    }

    func testSCCParityAndKnownPAC() {
        XCTAssertEqual(MP4SubGenSCC.withParity(0x14), 0x94)
        XCTAssertEqual(MP4SubGenSCC.withParity(0x20), 0x20)
        XCTAssertEqual(MP4SubGenSCC.withParity(0x2E), 0xAE)
        XCTAssertEqual(MP4SubGenSCC.withParity(0x2F), 0x2F)
        XCTAssertEqual(MP4SubGenSCC.withParity(0x2C), 0x2C)
        XCTAssertEqual(MP4SubGenSCC.withParity(0x40), 0x40)
        XCTAssertEqual(MP4SubGenSCC.withParity(0x60), 0xE0)
        XCTAssertEqual(MP4SubGenSCC.pacWord(row: 1), "9140")
        XCTAssertEqual(MP4SubGenSCC.pacWord(row: 14), "9440")
        XCTAssertEqual(MP4SubGenSCC.pacWord(row: 15), "94E0")
        for row in 1...15 {
            let word = MP4SubGenSCC.pacWord(row: row)
            XCTAssertEqual(word.count, 4, "row \(row)")
            XCTAssertTrue(hasOddParity(hexByte(word, at: 0)))
            XCTAssertTrue(hasOddParity(hexByte(word, at: 2)))
        }
    }

    func testSCCPopOnWords() throws {
        let text = try MP4SubGenSCC.document(
            cues: [MP4SubGenCue(lines: ["hi", "ok"])],
            holdSeconds: 2
        )
        XCTAssertTrue(text.hasPrefix("Scenarist_SCC V1.0\n"))
        XCTAssertTrue(text.contains(
            "00:00:00:00\t9420 9420 94AE 94AE 9440 9440 C849 94E0 94E0 4FCB 942F 942F"
        ))
        XCTAssertTrue(text.contains("00:00:02:00\t942C 942C"))
        XCTAssertEqual(text.components(separatedBy: "942C").count - 1, 2)
    }

    func testSCCOddLengthPadsAndThreeLinesUseLowerRows() throws {
        let padded = try MP4SubGenSCC.document(
            cues: [MP4SubGenCue(lines: ["A", "BB"])],
            holdSeconds: 1
        )
        XCTAssertTrue(padded.contains("C180"))
        XCTAssertTrue(padded.contains("C2C2"))

        let three = try MP4SubGenSCC.document(
            cues: [MP4SubGenCue(lines: ["AA", "BB", "CC"])],
            holdSeconds: 1
        )
        let row13 = try XCTUnwrap(three.range(of: "13E0 13E0"))
        let row14 = try XCTUnwrap(three.range(of: "9440 9440"))
        let row15 = try XCTUnwrap(three.range(of: "94E0 94E0"))
        XCTAssertLessThan(row13.lowerBound, row14.lowerBound)
        XCTAssertLessThan(row14.lowerBound, row15.lowerBound)
    }

    func testSCCClearsOnlyAtTheEnd() throws {
        let text = try MP4SubGenSCC.document(
            cues: [
                MP4SubGenCue(lines: ["AA", "BB"]),
                MP4SubGenCue(lines: ["CC", "DD"])
            ],
            holdSeconds: 1
        )
        let body = text.split(separator: "\n").map(String.init).filter { $0.contains("\t") }
        XCTAssertEqual(body.count, 3)
        XCTAssertTrue(body[0].hasPrefix("00:00:00:00\t"))
        XCTAssertTrue(body[1].hasPrefix("00:00:01:00\t"))
        XCTAssertEqual(body[2], "00:00:02:00\t942C 942C")
        XCTAssertFalse(body[0].contains("942C"))
        XCTAssertFalse(body[1].contains("942C"))
        XCTAssertTrue(body[0].contains("942F 942F"))
        XCTAssertTrue(body[1].contains("942F 942F"))
    }

    func testSCCRejectsALongLineAndACharacterOutsideTheBasicSet() {
        let long = String(repeating: "A", count: 33)
        XCTAssertThrowsError(
            try MP4SubGenSCC.document(cues: [MP4SubGenCue(lines: [long, "OK"])], holdSeconds: 1)
        ) { error in
            guard case let MP4SubGenError.usage(message) = error else {
                return XCTFail("expected usage, got \(error)")
            }
            XCTAssertTrue(message.contains("32"))
        }
        XCTAssertThrowsError(
            try MP4SubGenSCC.document(cues: [MP4SubGenCue(lines: ["Hello 🎬", "Second line."])], holdSeconds: 1)
        )
    }

    func testMissingFFmpegDoesNotRun() throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let output = directory.appendingPathComponent("out.mp4").path
        let options = try generate(["mp4subgen", "tx3g", "-o", output, "--srt"])
        let runner = MP4SubGen.Runner(
            locate: { nil },
            run: { _, _ in
                MP4SubGen.RunResult(status: 0, standardError: "should not run")
            }
        )
        XCTAssertThrowsError(try MP4SubGen.write(options, runner: runner)) { error in
            guard case MP4SubGenError.missingFFmpeg = error else {
                return XCTFail("expected missing ffmpeg, got \(error)")
            }
            XCTAssertEqual((error as? MP4SubGenError)?.exitCode, 1)
            XCTAssertTrue(error.localizedDescription.contains("ffmpeg not found"))
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: output))
        XCTAssertFalse(FileManager.default.fileExists(atPath: MP4SubGen.expectedSRTPath(for: output)))
    }

    func testFFmpegFailureReportsTheStatus() throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let output = directory.appendingPathComponent("out.mov").path
        try Data("partial".utf8).write(to: URL(fileURLWithPath: output))
        let options = try generate(["mp4subgen", "c608", "-o", output])
        let runner = MP4SubGen.Runner(
            locate: { "/usr/bin/ffmpeg" },
            run: { _, _ in
                MP4SubGen.RunResult(status: 7, standardError: "boom\n")
            }
        )
        XCTAssertThrowsError(try MP4SubGen.write(options, runner: runner)) { error in
            guard case let MP4SubGenError.ffmpegFailed(status, _) = error else {
                return XCTFail("expected ffmpeg failure, got \(error)")
            }
            XCTAssertEqual(status, 7)
            XCTAssertTrue(error.localizedDescription.contains("boom"))
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: output))
    }

    func testTX3GCommandWritesMovTextAndOptionalSRT() throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let output = directory.appendingPathComponent("clip.mp4").path
        let options = try generate([
            "mp4subgen", "tx3g", "-o", output, "--duration", "1", "--srt",
            "--text", "Alpha line.\nSecond line.\n\nBeta line.\nAnother line."
        ])
        let seen = LaunchBox()
        let runner = MP4SubGen.Runner(
            locate: { "/usr/bin/ffmpeg" },
            run: { _, arguments in
                seen.store(arguments)
                try Data().write(to: URL(fileURLWithPath: output))
                return MP4SubGen.RunResult(status: 0, standardError: "")
            }
        )
        try MP4SubGen.write(options, runner: runner)
        XCTAssertTrue(seen.arguments.contains("mov_text"))
        XCTAssertTrue(seen.arguments.contains("libx264"))
        XCTAssertTrue(seen.arguments.contains("yuv420p"))
        XCTAssertTrue(seen.arguments.contains("0:v"))
        XCTAssertTrue(seen.arguments.contains("1:s"))
        let subtitle = try XCTUnwrap(seen.subtitleText)
        let cues = try SRTDocument.parse(subtitle)
        XCTAssertEqual(cues.map(\.text), [
            "Alpha line.\nSecond line.",
            "Beta line.\nAnother line."
        ])
        let expected = try String(
            contentsOf: URL(fileURLWithPath: MP4SubGen.expectedSRTPath(for: output)),
            encoding: .utf8
        )
        XCTAssertEqual(expected, subtitle)
    }

    func testC608CommandCopiesTheSCC() throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let output = directory.appendingPathComponent("clip.mov").path
        let options = try generate([
            "mp4subgen", "c608", "-o", output, "--duration", "1",
            "--text", "Hi there.\nSecond line.\n\nNext cue.\nAlso two."
        ])
        let seen = LaunchBox()
        let runner = MP4SubGen.Runner(
            locate: { "/usr/bin/ffmpeg" },
            run: { _, arguments in
                seen.store(arguments)
                try Data().write(to: URL(fileURLWithPath: output))
                return MP4SubGen.RunResult(status: 0, standardError: "")
            }
        )
        try MP4SubGen.write(options, runner: runner)
        XCTAssertEqual(seen.arguments.last, output)
        let codecIndex = try XCTUnwrap(seen.arguments.firstIndex(of: "-c:s"))
        XCTAssertEqual(seen.arguments[codecIndex + 1], "copy")
        XCTAssertTrue(seen.arguments.contains("scc"))
        let scc = try XCTUnwrap(seen.subtitleText)
        XCTAssertTrue(scc.hasPrefix("Scenarist_SCC V1.0"))
        XCTAssertTrue(scc.contains("942F 942F"))
        XCTAssertEqual(scc.components(separatedBy: "942C").count - 1, 2)
        XCTAssertFalse(FileManager.default.fileExists(atPath: MP4SubGen.expectedSRTPath(for: output)))
    }

    func testTX3GRoundTrip() throws {
        try requireFFmpeg()
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let output = directory.appendingPathComponent("clip.mp4").path
        let options = try generate([
            "mp4subgen", "tx3g", "-o", output, "--duration", "1", "--srt",
            "--text", "Alpha line.\nSecond line.\n\nBeta line.\nAnother line."
        ])
        try MP4SubGen.write(options)
        XCTAssertEqual(try codecTag(of: output), "tx3g")
        let extracted = try extractSRT(from: output)
        let cues = try SRTDocument.parse(extracted)
        XCTAssertEqual(cues.map(\.text), [
            "Alpha line.\nSecond line.",
            "Beta line.\nAnother line."
        ])
        let expected = try String(
            contentsOf: URL(fileURLWithPath: MP4SubGen.expectedSRTPath(for: output)),
            encoding: .utf8
        )
        XCTAssertEqual(try SRTDocument.parse(expected).map(\.text), cues.map(\.text))
    }

    func testC608RoundTrip() throws {
        try requireFFmpeg()
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let output = directory.appendingPathComponent("clip.mov").path
        let options = try generate([
            "mp4subgen", "c608", "-o", output, "--duration", "1", "--srt",
            "--text", "Alpha line.\nSecond line.\n\nBeta line.\nAnother line."
        ])
        try MP4SubGen.write(options)
        XCTAssertEqual(try codecTag(of: output), "c608")
        let extracted = try extractSRT(from: output)
        XCTAssertEqual(
            captionLines(extracted),
            ["ALPHA LINE.", "SECOND LINE.", "BETA LINE.", "ANOTHER LINE."]
        )
        let expected = try String(
            contentsOf: URL(fileURLWithPath: MP4SubGen.expectedSRTPath(for: output)),
            encoding: .utf8
        )
        XCTAssertEqual(try SRTDocument.parse(expected).map(\.text), [
            "Alpha line.\nSecond line.",
            "Beta line.\nAnother line."
        ])
    }

    private func generate(_ arguments: [String]) throws -> MP4SubGenOptions {
        let invocation = try MP4SubGenCommand.parse(arguments)
        guard case let .generate(options) = invocation else {
            throw MP4SubGenError.usage("expected generate")
        }
        return options
    }

    private func assertUsage(_ arguments: [String], containing needle: String) {
        XCTAssertThrowsError(try MP4SubGenCommand.parse(arguments)) { error in
            guard case let MP4SubGenError.usage(message) = error else {
                return XCTFail("expected usage, got \(error)")
            }
            XCTAssertTrue(message.contains(needle), message)
            XCTAssertEqual((error as? MP4SubGenError)?.exitCode, 2)
        }
    }

    private func makeDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("mp4subgen-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    private func requireFFmpeg() throws {
        guard ExternalTool.locate(.primary, customPath: nil)?["ffmpeg"] != nil else {
            throw XCTSkip("ffmpeg is not installed")
        }
    }

    private func codecTag(of mediaPath: String) throws -> String {
        let ffprobe = try tool(named: "ffprobe")
        let result = try run(ffprobe, [
            "-v", "error",
            "-select_streams", "s:0",
            "-show_entries", "stream=codec_tag_string",
            "-of", "default=noprint_wrappers=1:nokey=1",
            mediaPath
        ])
        XCTAssertEqual(result.status, 0, result.standardError)
        return result.standardOutput.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func extractSRT(from mediaPath: String) throws -> String {
        let ffmpeg = try tool(named: "ffmpeg")
        let output = URL(fileURLWithPath: mediaPath)
            .deletingLastPathComponent()
            .appendingPathComponent("extracted-\(UUID().uuidString).srt")
        let result = try run(ffmpeg, [
            "-hide_banner", "-loglevel", "error", "-nostdin", "-y",
            "-i", mediaPath,
            "-map", "0:s",
            "-c:s", "srt",
            "-f", "srt",
            output.path
        ])
        XCTAssertEqual(result.status, 0, result.standardError)
        return try String(contentsOf: output, encoding: .utf8)
    }

    private func captionLines(_ raw: String) -> [String] {
        let cleaned = ClosedCaptionText.clean(raw)
        let cues = (try? SRTDocument.parse(cleaned)) ?? []
        return cues.flatMap { cue in
            cue.text.split(separator: "\n", omittingEmptySubsequences: false).map {
                $0.trimmingCharacters(in: .whitespaces).uppercased()
            }
        }.filter { !$0.isEmpty }
    }

    private func tool(named name: String) throws -> String {
        if name == "ffmpeg", let path = ExternalTool.locate(.primary, customPath: nil)?["ffmpeg"] {
            return path
        }
        if let ffmpeg = ExternalTool.locate(.primary, customPath: nil)?["ffmpeg"] {
            let sibling = (ffmpeg as NSString).deletingLastPathComponent + "/" + name
            if FileManager.default.isExecutableFile(atPath: sibling) {
                return sibling
            }
        }
        let result = try run("/usr/bin/env", ["which", name])
        let path = result.standardOutput.trimmingCharacters(in: .whitespacesAndNewlines)
        if result.status == 0, !path.isEmpty {
            return path
        }
        throw MP4SubGenError.missingFFmpeg
    }

    private func run(_ executable: String, _ arguments: [String]) throws -> ToolOutput {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe
        try process.run()
        let stdout = (try? stdoutPipe.fileHandleForReading.readToEnd()) ?? Data()
        let stderr = (try? stderrPipe.fileHandleForReading.readToEnd()) ?? Data()
        process.waitUntilExit()
        return ToolOutput(
            status: process.terminationStatus,
            standardOutput: String(data: stdout, encoding: .utf8) ?? "",
            standardError: String(data: stderr, encoding: .utf8) ?? ""
        )
    }

    private func hasOddParity(_ byte: UInt8) -> Bool {
        var bits = 0
        var value = byte
        while value != 0 {
            bits += Int(value & 1)
            value >>= 1
        }
        return bits & 1 == 1
    }

    private func hexByte(_ word: String, at offset: Int) -> UInt8 {
        let start = word.index(word.startIndex, offsetBy: offset)
        let end = word.index(start, offsetBy: 2)
        return UInt8(word[start..<end], radix: 16) ?? 0
    }
}

/// Remembers the ffmpeg arguments and the subtitle file they point at.
private final class LaunchBox: @unchecked Sendable {
    private let lock = NSLock()
    private var storedArguments: [String] = []
    private var storedSubtitle: String?

    func store(_ arguments: [String]) {
        let subtitle = arguments.enumerated().first { item in
            item.element == "-i" && item.offset > 0 && arguments[item.offset - 1] != "lavfi"
        }.map { arguments[$0.offset + 1] }
        let text = subtitle.flatMap { try? String(contentsOfFile: $0, encoding: .utf8) }
        lock.lock()
        storedArguments = arguments
        storedSubtitle = text
        lock.unlock()
    }

    var arguments: [String] {
        lock.lock()
        defer { lock.unlock() }
        return storedArguments
    }

    var subtitleText: String? {
        lock.lock()
        defer { lock.unlock() }
        return storedSubtitle
    }
}

private struct ToolOutput {
    var status: Int32
    var standardOutput: String
    var standardError: String
}
