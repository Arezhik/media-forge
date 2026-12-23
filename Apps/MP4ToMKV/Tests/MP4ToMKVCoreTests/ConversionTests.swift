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
        let converter = FileConverter(run: successRun(bytes: Data("mkv".utf8), captured: { arguments = $0 }))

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
        let converter = FileConverter(run: successRun(status: 1, bytes: Data([9, 9])))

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
        let converter = FileConverter(run: successRun(bytes: Data("new".utf8)))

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
        let converter = FileConverter(run: successRun(bytes: Data("new".utf8)))

        let status = converter.convert(file: m4v, sourceRoot: source, backupRoot: backup, mkvmergePath: "/usr/bin/mkvmerge")

        let output = source.appendingPathComponent("Movie.m4v_to_mkv_converted.mkv")
        XCTAssertEqual(status, .converted(output: output, backup: backup.appendingPathComponent("Movie.m4v")))
        XCTAssertTrue(FileManager.default.fileExists(atPath: output.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: source.appendingPathComponent("Movie.mkv").path))
    }

    func testFailureLeavesTheOriginal() throws {
        let original = Data("stay".utf8)
        let file = try write(original, to: "Movie.mp4")
        let converter = FileConverter(run: { _, args in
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
        let converter = FileConverter(run: successRun(status: 0, bytes: Data()))

        let status = converter.convert(file: file, sourceRoot: source, backupRoot: backup, mkvmergePath: "/usr/bin/mkvmerge")

        guard case .failed = status else {
            return XCTFail("expected failure, got \(status)")
        }
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: source.appendingPathComponent("Empty.mkv").path))
    }

    func testMissingExecutableLeavesTheOriginal() throws {
        let file = try write(Data("stay".utf8), to: "Movie.mp4")
        let converter = FileConverter()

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
        let converter = FileConverter(run: { _, args in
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

    private func successRun(
        status: Int32 = 0,
        bytes: Data,
        captured: (([String]) -> Void)? = nil
    ) -> (String, [String]) throws -> ToolCommandResult {
        return { _, args in
            captured?(args)
            if !bytes.isEmpty {
                try bytes.write(to: URL(fileURLWithPath: args[1]))
            } else {
                try Data().write(to: URL(fileURLWithPath: args[1]))
            }
            return ToolCommandResult(status: status, standardOutput: Data(), standardError: Data())
        }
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
