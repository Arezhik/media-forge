import XCTest
@testable import MP4ToMKVCore

final class ConversionTests: XCTestCase {
    private var source: URL!
    private var backup: URL!

    override func setUpWithError() throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("mp4tomkv-convert-\(UUID().uuidString)")
        source = base.appendingPathComponent("source")
        backup = base.appendingPathComponent("backup")
        try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: backup, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let source {
            try? FileManager.default.removeItem(at: source.deletingLastPathComponent())
        }
    }

    func testBackupMoveKeepsSubfolders() throws {
        let original = Data("episode".utf8)
        let file = try write(original, to: "Season/Episode.mp4")
        var arguments: [String] = []
        let converter = makeConverter(run: successRun(bytes: Data("mkv".utf8), captured: { arguments = $0 }))

        let status = converter.convert(file: file, sourceRoot: source, backupRoot: backup, mkvmergePath: "/usr/bin/mkvmerge")

        let output = source.appendingPathComponent("Season/Episode.mkv")
        let moved = backup.appendingPathComponent("Season/Episode.mp4")
        XCTAssertEqual(status, .converted(output: output, backup: moved))
        XCTAssertEqual(arguments.first, "-o")
        XCTAssertEqual(arguments.count, 3)
        XCTAssertTrue(arguments[1].hasPrefix("/"))
        XCTAssertTrue(arguments[1].hasSuffix(".mkv"))
        XCTAssertNotEqual(arguments[1], output.path)
        XCTAssertEqual(arguments[2], file.path)
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
        XCTAssertEqual(try Data(contentsOf: moved), original)
        XCTAssertEqual(try Data(contentsOf: output), Data("mkv".utf8))
        let seasonNames = try FileManager.default.contentsOfDirectory(atPath: source.appendingPathComponent("Season").path)
        XCTAssertEqual(seasonNames, ["Episode.mkv"])
    }

    func testExitOneStillMovesTheOriginal() throws {
        let file = try write(Data("movie".utf8), to: "Movie.m4v")
        let converter = makeConverter(run: successRun(status: 1, bytes: Data([9, 9])))

        let status = converter.convert(file: file, sourceRoot: source, backupRoot: backup, mkvmergePath: "/usr/bin/mkvmerge")

        XCTAssertEqual(
            status,
            .converted(
                output: source.appendingPathComponent("Movie.mkv"),
                backup: backup.appendingPathComponent("Movie.m4v")
            )
        )
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
    }

    func testCollisionUsesOriginalFileName() throws {
        let existing = Data("keep".utf8)
        _ = try write(existing, to: "Movie.mkv")
        let mp4 = try write(Data("mp4".utf8), to: "Movie.mp4")
        let converter = makeConverter(run: successRun(bytes: Data("new".utf8)))

        let status = converter.convert(file: mp4, sourceRoot: source, backupRoot: backup, mkvmergePath: "/usr/bin/mkvmerge")

        let output = source.appendingPathComponent("Movie.mp4_to_mkv_converted.mkv")
        XCTAssertEqual(status, .converted(output: output, backup: backup.appendingPathComponent("Movie.mp4")))
        XCTAssertEqual(try Data(contentsOf: source.appendingPathComponent("Movie.mkv")), existing)
        XCTAssertEqual(try Data(contentsOf: output), Data("new".utf8))
        XCTAssertFalse(FileManager.default.fileExists(atPath: mp4.path))
    }

    func testM4VCollisionUsesOriginalFileName() throws {
        _ = try write(Data("keep".utf8), to: "Movie.mkv")
        let m4v = try write(Data("m4v".utf8), to: "Movie.m4v")
        let converter = makeConverter(run: successRun(bytes: Data("new".utf8)))

        let status = converter.convert(file: m4v, sourceRoot: source, backupRoot: backup, mkvmergePath: "/usr/bin/mkvmerge")

        let output = source.appendingPathComponent("Movie.m4v_to_mkv_converted.mkv")
        XCTAssertEqual(status, .converted(output: output, backup: backup.appendingPathComponent("Movie.m4v")))
        XCTAssertTrue(FileManager.default.fileExists(atPath: output.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: source.appendingPathComponent("Movie.mkv").path))
    }

    func testFailureLeavesTheOriginal() throws {
        let original = Data("stay".utf8)
        let file = try write(original, to: "Movie.mp4")
        let converter = makeConverter(run: { _, args in
            try Data([1, 2, 3]).write(to: URL(fileURLWithPath: args[1]))
            return ToolCommandResult(status: 2, standardOutput: Data(), standardError: Data())
        })

        let status = converter.convert(file: file, sourceRoot: source, backupRoot: backup, mkvmergePath: "/usr/bin/mkvmerge")

        guard case .failed = status else {
            return XCTFail("expected failure, got \(status)")
        }
        XCTAssertEqual(try Data(contentsOf: file), original)
        let names = try FileManager.default.contentsOfDirectory(atPath: source.path)
        XCTAssertEqual(names, ["Movie.mp4"])
        let backupNames = try FileManager.default.contentsOfDirectory(atPath: backup.path)
        XCTAssertEqual(backupNames, [])
    }

    func testEmptyOutputLeavesTheOriginal() throws {
        let file = try write(Data("stay".utf8), to: "Empty.mp4")
        let converter = makeConverter(run: successRun(status: 0, bytes: Data()))

        let status = converter.convert(file: file, sourceRoot: source, backupRoot: backup, mkvmergePath: "/usr/bin/mkvmerge")

        guard case .failed = status else {
            return XCTFail("expected failure, got \(status)")
        }
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: source.appendingPathComponent("Empty.mkv").path))
    }

    func testMissingExecutableLeavesTheOriginal() throws {
        let file = try write(Data("stay".utf8), to: "Movie.mp4")
        let converter = makeConverter(run: { _, _ in
            throw ToolCommandError.couldNotStart
        })

        let status = converter.convert(
            file: file,
            sourceRoot: source,
            backupRoot: backup,
            mkvmergePath: "/no/such/mkvmerge-\(UUID().uuidString)"
        )

        guard case .failed = status else {
            return XCTFail("expected failure, got \(status)")
        }
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))
        let names = try FileManager.default.contentsOfDirectory(atPath: source.path)
        XCTAssertEqual(names, ["Movie.mp4"])
    }

    func testBatchContinuesAfterFailure() throws {
        let bad = try write(Data("bad".utf8), to: "Bad.mp4")
        let good = try write(Data("good".utf8), to: "Nested/Good.m4v")
        let converter = makeConverter(run: { _, args in
            if args[2].hasSuffix("Bad.mp4") {
                try Data([7]).write(to: URL(fileURLWithPath: args[1]))
                return ToolCommandResult(status: 2, standardOutput: Data(), standardError: Data())
            }
            try Data("ok".utf8).write(to: URL(fileURLWithPath: args[1]))
            return ToolCommandResult(status: 0, standardOutput: Data(), standardError: Data())
        })

        let results = converter.convertAll(
            files: [bad, good],
            sourceRoot: source,
            backupRoot: backup,
            mkvmergePath: "/usr/bin/mkvmerge"
        )

        XCTAssertEqual(results.count, 2)
        guard case .failed = results[0].status else {
            return XCTFail("first file should fail")
        }
        XCTAssertEqual(
            results[1].status,
            .converted(
                output: source.appendingPathComponent("Nested/Good.mkv"),
                backup: backup.appendingPathComponent("Nested/Good.m4v")
            )
        )
        XCTAssertTrue(FileManager.default.fileExists(atPath: bad.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: good.path))
        XCTAssertEqual(try Data(contentsOf: backup.appendingPathComponent("Nested/Good.m4v")), Data("good".utf8))
    }

    func testToolCommandRunsEcho() throws {
        let result = try ToolCommand.run(executable: "/bin/echo", arguments: ["hello"])
        XCTAssertEqual(result.status, 0)
        XCTAssertEqual(String(data: result.standardOutput, encoding: .utf8), "hello\n")
    }

    func testToolCommandCancellationStopsRunningProcess() {
        let cancellation = ConversionCancellation()
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.2) {
            cancellation.cancel()
        }
        XCTAssertThrowsError(
            try ToolCommand.run(executable: "/bin/sleep", arguments: ["10"], cancellation: cancellation)
        ) { error in
            XCTAssertEqual(error as? ToolCommandError, .cancelled)
        }
    }

    func testMatchingSRTSidecarsAreAddedAndUnrelatedSidecarsAreIgnored() throws {
        let file = try write(Data("mp4".utf8), to: "Movie.mp4")
        let english = try write(Data("english".utf8), to: "Movie.eng.srt")
        let defaultSubtitle = try write(Data("default".utf8), to: "Movie.srt")
        _ = try write(Data("other".utf8), to: "Movie2.srt")
        var remuxArguments: [String] = []
        let converter = makeConverter(
            locateTool: { $0 == "ffprobe" ? "/mock/ffprobe" : nil },
            run: successRun(bytes: Data("mkv".utf8), captured: { remuxArguments = $0 })
        )

        let status = converter.convert(file: file, sourceRoot: source, backupRoot: backup, mkvmergePath: "/usr/bin/mkvmerge")

        XCTAssertEqual(
            status,
            .converted(
                output: source.appendingPathComponent("Movie.mkv"),
                backup: backup.appendingPathComponent("Movie.mp4")
            )
        )
        XCTAssertTrue(remuxArguments.contains(english.path))
        XCTAssertTrue(remuxArguments.contains(defaultSubtitle.path))
        XCTAssertFalse(remuxArguments.contains(source.appendingPathComponent("Movie2.srt").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: english.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: defaultSubtitle.path))
    }

    func testMissingFFprobeFailsWithoutTouchingSourceOrExistingOutput() throws {
        let file = try write(Data("mp4".utf8), to: "Movie.mp4")
        let existingOutput = try write(Data("keep".utf8), to: "Movie.mkv")
        let converter = makeConverter(
            locateTool: { _ in nil },
            run: { _, _ in
                XCTFail("No conversion command should run when ffprobe is unavailable")
                return ToolCommandResult(status: 0, standardOutput: Data(), standardError: Data())
            }
        )

        let status = converter.convert(file: file, sourceRoot: source, backupRoot: backup, mkvmergePath: "/usr/bin/mkvmerge")

        guard case .failed(let message) = status else {
            return XCTFail("expected missing ffprobe failure, got \(status)")
        }
        XCTAssertTrue(message.contains("ffprobe"))
        XCTAssertEqual(try Data(contentsOf: file), Data("mp4".utf8))
        XCTAssertEqual(try Data(contentsOf: existingOutput), Data("keep".utf8))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: backup.path), [])
    }

    func testMissingFFprobeLeavesMatchingSidecarUntouched() throws {
        let file = try write(Data("mp4".utf8), to: "Movie.mp4")
        let sidecar = try write(Data("subtitle".utf8), to: "Movie.eng.srt")
        let existingOutput = try write(Data("keep".utf8), to: "Movie.mkv")
        var remuxArguments: [String] = []
        let converter = makeConverter(
            locateTool: { _ in nil },
            run: { executable, arguments in
                remuxArguments = arguments
                try Data("mkv".utf8).write(to: URL(fileURLWithPath: arguments[1]))
                return ToolCommandResult(status: 0, standardOutput: Data(), standardError: Data())
            }
        )

        let status = converter.convert(file: file, sourceRoot: source, backupRoot: backup, mkvmergePath: "/usr/bin/mkvmerge")

        guard case .failed = status else {
            return XCTFail("expected missing ffprobe failure, got \(status)")
        }
        XCTAssertTrue(remuxArguments.isEmpty)
        XCTAssertEqual(try Data(contentsOf: file), Data("mp4".utf8))
        XCTAssertTrue(FileManager.default.fileExists(atPath: sidecar.path))
        XCTAssertEqual(try Data(contentsOf: existingOutput), Data("keep".utf8))
    }

    func testCancellingCurrentCommandLeavesOriginalInPlace() throws {
        let original = try write(Data("mp4".utf8), to: "Movie.mp4")
        let cancellation = ConversionCancellation()
        let converter = makeConverter(run: { _, arguments in
            try Data("partial".utf8).write(to: URL(fileURLWithPath: arguments[1]))
            cancellation.cancel()
            return ToolCommandResult(status: 0, standardOutput: Data(), standardError: Data())
        })

        let status = converter.convert(
            file: original,
            sourceRoot: source,
            backupRoot: backup,
            mkvmergePath: "/usr/bin/mkvmerge",
            cancellation: cancellation
        )

        XCTAssertEqual(status, .cancelled)
        XCTAssertTrue(FileManager.default.fileExists(atPath: original.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: source.appendingPathComponent("Movie.mkv").path))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: backup.path), [])
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: source.path), ["Movie.mp4"])
    }

    func testCancellingBatchDoesNotStartLaterFiles() throws {
        let current = try write(Data("one".utf8), to: "One.mp4")
        let waiting = try write(Data("two".utf8), to: "Two.mp4")
        let cancellation = ConversionCancellation()
        var commandsRun = 0
        let converter = makeConverter(run: { _, arguments in
            commandsRun += 1
            try Data("partial".utf8).write(to: URL(fileURLWithPath: arguments[1]))
            cancellation.cancel()
            return ToolCommandResult(status: 0, standardOutput: Data(), standardError: Data())
        })

        let results = converter.convertAll(
            files: [current, waiting],
            sourceRoot: source,
            backupRoot: backup,
            mkvmergePath: "/usr/bin/mkvmerge",
            cancellation: cancellation
        )

        XCTAssertEqual(results.map(\.status), [.cancelled])
        XCTAssertEqual(commandsRun, 1)
        XCTAssertTrue(FileManager.default.fileExists(atPath: current.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: waiting.path))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: backup.path), [])
    }

    func testC608TracksAreExtractedAndMuxedAlongsideSidecars() throws {
        let file = try write(Data("mp4".utf8), to: "Movie.m4v")
        let sidecar = try write(Data("subtitle".utf8), to: "Movie.srt")
        let probe = Data("""
        {"streams":[
          {"codec_tag_string":"tx3g"},
          {"codec_tag_string":"c608","tags":{"language":"eng","title":"English CC"}},
          {"codec_tag_string":"c608","tags":{"language":"spa"}}
        ]}
        """.utf8)
        var remuxArguments: [String] = []
        var extractedMaps: [String] = []
        var extractionArguments: [[String]] = []
        let converter = makeConverter(probeData: probe, run: { executable, arguments in
            if executable == "/mock/ffmpeg" {
                if let mapIndex = arguments.firstIndex(of: "-map"), arguments.indices.contains(mapIndex + 1) {
                    extractedMaps.append(arguments[mapIndex + 1])
                }
                extractionArguments.append(arguments)
                try Data("subtitle data".utf8).write(to: URL(fileURLWithPath: arguments.last!))
                return ToolCommandResult(status: 0, standardOutput: Data(), standardError: Data())
            }
            remuxArguments = arguments
            try Data("mkv".utf8).write(to: URL(fileURLWithPath: arguments[1]))
            return ToolCommandResult(status: 0, standardOutput: Data(), standardError: Data())
        })

        let status = converter.convert(file: file, sourceRoot: source, backupRoot: backup, mkvmergePath: "/usr/bin/mkvmerge")

        XCTAssertEqual(
            status,
            .converted(
                output: source.appendingPathComponent("Movie.mkv"),
                backup: backup.appendingPathComponent("Movie.m4v")
            )
        )
        XCTAssertEqual(extractedMaps, ["0:s:1", "0:s:2"])
        XCTAssertTrue(remuxArguments.contains(sidecar.path))
        XCTAssertEqual(remuxArguments.filter { $0.hasSuffix(".mp4tomkv-c608.srt") }.count, 2)
        XCTAssertTrue(extractionArguments[0].contains("language=eng"))
        XCTAssertTrue(extractionArguments[0].contains("title=English CC"))
        XCTAssertTrue(remuxArguments.contains("--language"))
        XCTAssertTrue(remuxArguments.contains("0:eng"))
        XCTAssertTrue(FileManager.default.fileExists(atPath: sidecar.path))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: source.path).sorted(), ["Movie.mkv", "Movie.srt"])
    }

    func testC608ExtractionFailureLeavesSourceAndSidecarInPlace() throws {
        let original = try write(Data("mp4".utf8), to: "Movie.mp4")
        let sidecar = try write(Data("subtitle".utf8), to: "Movie.srt")
        let probe = Data(#"{"streams":[{"codec_tag_string":"c608"}]}"#.utf8)
        let converter = makeConverter(probeData: probe, run: { executable, arguments in
            if executable == "/mock/ffmpeg" {
                try Data("partial".utf8).write(to: URL(fileURLWithPath: arguments.last!))
                return ToolCommandResult(status: 1, standardOutput: Data(), standardError: Data())
            }
            XCTFail("mkvmerge should not run after c608 extraction fails")
            return ToolCommandResult(status: 0, standardOutput: Data(), standardError: Data())
        })

        let status = converter.convert(file: original, sourceRoot: source, backupRoot: backup, mkvmergePath: "/usr/bin/mkvmerge")

        guard case .failed = status else {
            return XCTFail("expected c608 extraction failure, got \(status)")
        }
        XCTAssertTrue(FileManager.default.fileExists(atPath: original.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: sidecar.path))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: source.path).sorted(), ["Movie.mp4", "Movie.srt"])
    }

    func testC608WithoutFFmpegFailsButKeepsOriginalAndSidecar() throws {
        let original = try write(Data("mp4".utf8), to: "Movie.mp4")
        let sidecar = try write(Data("subtitle".utf8), to: "Movie.srt")
        let existingOutput = try write(Data("keep".utf8), to: "Movie.mkv")
        let probe = Data(#"{"streams":[{"codec_tag_string":"c608"}]}"#.utf8)
        let converter = makeConverter(
            probeData: probe,
            locateTool: { $0 == "ffprobe" ? "/mock/ffprobe" : nil },
            run: { _, _ in
                XCTFail("No conversion command should run without ffmpeg for detected c608")
                return ToolCommandResult(status: 0, standardOutput: Data(), standardError: Data())
            }
        )

        let status = converter.convert(file: original, sourceRoot: source, backupRoot: backup, mkvmergePath: "/usr/bin/mkvmerge")

        guard case .failed = status else {
            return XCTFail("expected missing ffmpeg failure, got \(status)")
        }
        XCTAssertTrue(FileManager.default.fileExists(atPath: original.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: sidecar.path))
        XCTAssertEqual(try Data(contentsOf: existingOutput), Data("keep".utf8))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: source.path).sorted(), ["Movie.mkv", "Movie.mp4", "Movie.srt"])
    }

    private func successRun(
        status: Int32 = 0,
        bytes: Data,
        captured: (([String]) -> Void)? = nil
    ) -> (String, [String]) throws -> ToolCommandResult {
        return { executable, args in
            if executable == "/mock/ffprobe" {
                return ToolCommandResult(
                    status: 0,
                    standardOutput: Data(#"{"streams":[]}"#.utf8),
                    standardError: Data()
                )
            }
            captured?(args)
            if !bytes.isEmpty {
                try bytes.write(to: URL(fileURLWithPath: args[1]))
            } else {
                try Data().write(to: URL(fileURLWithPath: args[1]))
            }
            return ToolCommandResult(status: status, standardOutput: Data(), standardError: Data())
        }
    }

    private func makeConverter(
        probeData: Data = Data(#"{"streams":[]}"#.utf8),
        locateTool: @escaping (String) -> String? = { "/mock/\($0)" },
        run: @escaping (String, [String]) throws -> ToolCommandResult
    ) -> FileConverter {
        FileConverter(
            run: { executable, arguments in
                if executable == "/mock/ffprobe" {
                    return ToolCommandResult(status: 0, standardOutput: probeData, standardError: Data())
                }
                return try run(executable, arguments)
            },
            locateTool: locateTool
        )
    }

    private func write(_ data: Data, to relative: String) throws -> URL {
        var url = source!
        for part in relative.split(separator: "/") {
            url = url.appendingPathComponent(String(part))
        }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url)
        return url
    }
}
