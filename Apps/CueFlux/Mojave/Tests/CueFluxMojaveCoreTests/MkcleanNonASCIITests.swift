import XCTest
@testable import CueFluxMojaveCore
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

final class MkcleanNonASCIITests: XCTestCase {
    func testNonASCIIFileNamesUseAnASCIIAliasAndKeepTheOriginalName() throws {
        let names = [
            "Café – 日本語 clip.mkv",
            "Buble\u{0301}.mkv",
            "Clip\u{2013}.mkv",
        ]
        for name in names {
            let run = try scriptedOptimize(fileName: name, parentName: "Movies", exitCode: 0)
            XCTAssertEqual(run.arguments.count, 2, name)
            XCTAssertTrue(MkcleanAliases.isInputAliasName(run.arguments[0]), name)
            XCTAssertTrue(MkcleanAliases.isTempOutputName(run.arguments[1]), name)
            XCTAssertEqual(
                run.arguments[0].replacingOccurrences(of: ".in.mkv", with: ""),
                run.arguments[1].replacingOccurrences(of: ".cueflux-tmp.mkv", with: ""),
                name
            )
            XCTAssertTrue(run.namesDuring.contains(run.arguments[0]), name)
            XCTAssertEqual(run.pwd, run.folder.resolvingSymlinksInPath().standardizedFileURL.path, name)
            let originalInode = try XCTUnwrap(inode(run.original.path), name)
            XCTAssertEqual(run.aliasInode, originalInode, name)
            XCTAssertEqual(run.aliasBody, MatroskaFixture.file(cuesAtFront: false), name)
            XCTAssertEqual(run.original.lastPathComponent, name)
            XCTAssertEqual(try Data(contentsOf: run.original), MatroskaFixture.file(cuesAtFront: true), name)
            XCTAssertTrue(staleNames(in: run.folder).isEmpty, name)
            XCTAssertTrue(succeeded(run.events), name)
        }
    }

    func testNonASCIIParentWithASCIIFileNameDoesNotAlias() throws {
        let run = try scriptedOptimize(fileName: "Show.mkv", parentName: "Café – 日本語", exitCode: 0)
        XCTAssertEqual(run.arguments, ["Show.mkv", ".Show.mkv.cueflux-tmp.mkv"])
        XCTAssertFalse(run.namesDuring.contains { MkcleanAliases.isInputAliasName($0) })
        XCTAssertEqual(run.pwd, run.folder.resolvingSymlinksInPath().standardizedFileURL.path)
        XCTAssertEqual(try Data(contentsOf: run.original), MatroskaFixture.file(cuesAtFront: true))
        XCTAssertEqual(run.original.lastPathComponent, "Show.mkv")
        XCTAssertTrue(staleNames(in: run.folder).isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: OptimizeTemp.url(beside: run.original).path))
        XCTAssertTrue(succeeded(run.events))
    }

    func testHardLinkFailureFallsBackToCopy() throws {
        let copied = FlagBox()
        let bridge = MkcleanFileBridge(
            link: { _, _ in throw LinkDenied() },
            copy: { source, destination in
                copied.mark()
                try MkcleanAliases.copyFile(from: source, to: destination)
            }
        )
        let run = try scriptedOptimize(
            fileName: "Café.mkv",
            parentName: "Movies",
            exitCode: 0,
            bridge: bridge
        )
        XCTAssertTrue(copied.wasSet)
        XCTAssertTrue(MkcleanAliases.isInputAliasName(run.arguments[0]))
        XCTAssertTrue(MkcleanAliases.isTempOutputName(run.arguments[1]))
        XCTAssertTrue(run.namesDuring.contains(run.arguments[0]))
        let originalInode = try XCTUnwrap(inode(run.original.path))
        XCTAssertNotEqual(run.aliasInode, originalInode)
        XCTAssertEqual(run.aliasBody, MatroskaFixture.file(cuesAtFront: false))
        XCTAssertEqual(try Data(contentsOf: run.original), MatroskaFixture.file(cuesAtFront: true))
        XCTAssertEqual(run.original.lastPathComponent, "Café.mkv")
        XCTAssertTrue(staleNames(in: run.folder).isEmpty)
        XCTAssertTrue(succeeded(run.events))
    }

    func testCopyFallbackStopsWhenFreeSpaceCannotHoldTheDuplicate() throws {
        let copied = FlagBox()
        let bridge = MkcleanFileBridge(
            link: { _, _ in throw LinkDenied() },
            copy: { _, _ in
                copied.mark()
            }
        )
        let calls = CallCounter()
        let size: Int64 = 2_000_000
        let free = OptimizeSpace.bytesNeeded(largestFile: size)
        let folder = try makeFolder(parentName: "Movies")
        let original = try write(MatroskaFixture.file(cuesAtFront: false), name: "Café.mkv", in: folder)
        let events = optimize(
            files: [scanned(original, size: size)],
            mkclean: calls,
            bridge: bridge,
            freeBytes: free
        )
        XCTAssertFalse(copied.wasSet)
        XCTAssertEqual(calls.callCount, 0)
        XCTAssertTrue(staleNames(in: folder).isEmpty)
        XCTAssertEqual(try Data(contentsOf: original), MatroskaFixture.file(cuesAtFront: false))
        XCTAssertTrue(events.contains { event in
            if case let .update(_, .failed(failure)) = event { return failure.tag == OptimizeFailureTag.diskFull }
            return false
        })
    }

    func testAliasAndTempAreRemovedWhenMkcleanFails() throws {
        let run = try scriptedOptimize(fileName: "Café.mkv", parentName: "Movies", exitCode: 7)
        XCTAssertTrue(MkcleanAliases.isInputAliasName(run.arguments[0]))
        XCTAssertTrue(run.namesDuring.contains(run.arguments[0]))
        XCTAssertEqual(try Data(contentsOf: run.original), MatroskaFixture.file(cuesAtFront: false))
        XCTAssertTrue(staleNames(in: run.folder).isEmpty)
        XCTAssertTrue(run.events.contains { event in
            if case let .update(_, .failed(failure)) = event { return failure.tag == OptimizeFailureTag.mkclean }
            return false
        })
    }

    func testAliasAndTempAreRemovedWhenTheRunIsCancelled() throws {
        let folder = try makeFolder(parentName: "Movies")
        let original = try write(MatroskaFixture.file(cuesAtFront: false), name: "Café – 日本語 clip.mkv", in: folder)
        let pause = PauseMkclean()
        let events = optimize(files: [scanned(original)], mkclean: pause) {
            XCTAssertEqual(pause.entered.wait(timeout: .now() + 5), .success)
            let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
            XCTAssertTrue(names.contains { MkcleanAliases.isInputAliasName($0) })
            pause.release()
        }
        XCTAssertTrue(staleNames(in: folder).isEmpty)
        XCTAssertEqual(try Data(contentsOf: original), MatroskaFixture.file(cuesAtFront: false))
        XCTAssertTrue(events.contains { event in
            if case .stopped = event { return true }
            return false
        })
    }

    func testAliasAndTempAreRemovedWhenMkcleanStalls() throws {
        let run = try scriptedOptimize(
            fileName: "Buble\u{0301}.mkv",
            parentName: "Movies",
            exitCode: 0,
            stall: true,
            timeouts: MkcleanTimeouts(stall: 0.8, drain: 0.5)
        )
        XCTAssertTrue(MkcleanAliases.isInputAliasName(run.arguments[0]))
        XCTAssertTrue(run.namesDuring.contains(run.arguments[0]))
        XCTAssertEqual(try Data(contentsOf: run.original), MatroskaFixture.file(cuesAtFront: false))
        XCTAssertTrue(staleNames(in: run.folder).isEmpty)
        XCTAssertTrue(run.events.contains { event in
            if case let .update(_, .failed(failure)) = event { return failure.tag == OptimizeFailureTag.timedOut }
            return false
        })
    }

    func testASCIIFileInAnASCIIFolderDoesNotAlias() throws {
        let run = try scriptedOptimize(fileName: "Show.mkv", parentName: "Movies", exitCode: 0)
        XCTAssertEqual(run.arguments, ["Show.mkv", ".Show.mkv.cueflux-tmp.mkv"])
        XCTAssertFalse(run.namesDuring.contains { MkcleanAliases.isInputAliasName($0) })
        XCTAssertEqual(run.pwd, run.folder.resolvingSymlinksInPath().standardizedFileURL.path)
        XCTAssertEqual(try Data(contentsOf: run.original), MatroskaFixture.file(cuesAtFront: true))
        XCTAssertFalse(FileManager.default.fileExists(atPath: OptimizeTemp.url(beside: run.original).path))
        XCTAssertTrue(staleNames(in: run.folder).isEmpty)
        XCTAssertTrue(succeeded(run.events))
    }

    func testStaleAliasSweepRemovesOnlyStrictUUIDNames() throws {
        let folder = try makeFolder(parentName: "Movies")
        let uuid = "AABBCCDD-EEFF-0011-2233-445566778899"
        let lower = "aabbccdd-eeff-0011-2233-445566778899"
        let remove = [
            ".cueflux-\(uuid).in.mkv",
            ".cueflux-\(lower).cueflux-tmp.mkv",
        ]
        let keep = [
            ".cueflux-not-a-uuid.in.mkv",
            ".cueflux-\(uuid).txt",
            ".cueflux-AABBCCDDEEFF00112233445566778899.in.mkv",
            ".cueflux-AABBCCDD-EEFF-0011-2233-44556677889.in.mkv",
            ".hidden.mkv",
            "Show.mkv",
            "Café.mkv",
            "notes.txt",
        ]
        for name in remove + keep {
            try Data("x".utf8).write(to: folder.appendingPathComponent(name))
        }
        MkcleanAliases.sweep(directory: folder)
        let left = Set((try FileManager.default.contentsOfDirectory(atPath: folder.path)))
        XCTAssertEqual(left, Set(keep))
    }

    func testScanStartSweepsStaleAliasesInTheFolderAndItsChildren() throws {
        let root = try makeFolder(parentName: "Library")
        let season = root.appendingPathComponent("Season", isDirectory: true)
        try FileManager.default.createDirectory(at: season, withIntermediateDirectories: true)
        let uuid = "00112233-4455-6677-8899-AABBCCDDEEFF"
        let rootAlias = root.appendingPathComponent(".cueflux-\(uuid).in.mkv")
        let nestedTemp = season.appendingPathComponent(".cueflux-\(uuid).cueflux-tmp.mkv")
        let hidden = root.appendingPathComponent(".hidden.mkv")
        let movie = root.appendingPathComponent("Movie.mkv")
        let keepDot = root.appendingPathComponent(".cueflux-notes.in.mkv")
        try Data("x".utf8).write(to: rootAlias)
        try Data("x".utf8).write(to: nestedTemp)
        try Data("x".utf8).write(to: hidden)
        try Data("x".utf8).write(to: movie)
        try Data("x".utf8).write(to: keepDot)
        let finished = expectation(description: "scan finished")
        _ = FolderScanner().scan(folder: root, scanChildFolders: true, onEvent: { _ in }, onFinish: { _ in
            finished.fulfill()
        })
        wait(for: [finished], timeout: 15)
        XCTAssertFalse(FileManager.default.fileExists(atPath: rootAlias.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: nestedTemp.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: hidden.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: movie.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: keepDot.path))
    }

    func testNotedArtifactsAreRemovedForQuit() throws {
        let folder = try makeFolder(parentName: "Movies")
        let original = try write(Data("original".utf8), name: "Café.mkv", in: folder)
        let alias = folder.appendingPathComponent(".cueflux-AABBCCDD-EEFF-0011-2233-445566778899.in.mkv")
        let temp = folder.appendingPathComponent(".cueflux-AABBCCDD-EEFF-0011-2233-445566778899.cueflux-tmp.mkv")
        try Data("alias".utf8).write(to: alias)
        try Data("temp".utf8).write(to: temp)
        let control = MkcleanControl()
        control.noteArtifacts(inputAlias: alias, tempOutput: temp)
        control.removeArtifacts()
        XCTAssertFalse(FileManager.default.fileExists(atPath: alias.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: temp.path))
        XCTAssertEqual(try Data(contentsOf: original), Data("original".utf8))
    }

    private struct ScriptRun {
        var folder: URL
        var original: URL
        var events: [OptimizeEvent]
        var pwd: String
        var arguments: [String]
        var namesDuring: [String]
        var aliasInode: UInt64?
        var aliasBody: Data?
    }

    private func scriptedOptimize(
        fileName: String,
        parentName: String,
        exitCode: Int32,
        bridge: MkcleanFileBridge = .live,
        stall: Bool = false,
        timeouts: MkcleanTimeouts = MkcleanTimeouts()
    ) throws -> ScriptRun {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("cueflux-nonascii-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let folder = root.appendingPathComponent(parentName, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let capture = root.appendingPathComponent("capture", isDirectory: true)
        try FileManager.default.createDirectory(at: capture, withIntermediateDirectories: true)
        let front = MatroskaFixture.file(cuesAtFront: true)
        let fixture = root.appendingPathComponent("front.mkv")
        try front.write(to: fixture)
        let original = try write(MatroskaFixture.file(cuesAtFront: false), name: fileName, in: folder)
        let script = try installScript(capture: capture, fixture: fixture, exitCode: exitCode, stall: stall)
        let runner = ProcessMkcleanRunner(executable: script.path, timeouts: timeouts)
        let events = optimize(files: [scanned(original)], mkclean: runner, bridge: bridge)
        let pwd = try text(capture.appendingPathComponent("pwd"))
        let arguments = try text(capture.appendingPathComponent("args"))
            .split(separator: "\n", omittingEmptySubsequences: true)
            .map(String.init)
        let names = try text(capture.appendingPathComponent("names"))
            .split(separator: "\n", omittingEmptySubsequences: true)
            .map(String.init)
        let inodeText = try? text(capture.appendingPathComponent("inode"))
        let aliasInode = inodeText.flatMap { UInt64($0) }
        let aliasBody = try? Data(contentsOf: capture.appendingPathComponent("alias-body"))
        return ScriptRun(
            folder: folder,
            original: original,
            events: events,
            pwd: URL(fileURLWithPath: pwd).resolvingSymlinksInPath().standardizedFileURL.path,
            arguments: arguments,
            namesDuring: names,
            aliasInode: aliasInode,
            aliasBody: aliasBody
        )
    }

    private func installScript(capture: URL, fixture: URL, exitCode: Int32, stall: Bool) throws -> URL {
        let capturePath = capture.path
        let fixturePath = fixture.path
        let finish: String
        if stall {
            finish = "echo go > '\(capturePath)/started'\nsleep 30\n"
        } else if exitCode != 0 {
            finish = "exit \(exitCode)\n"
        } else {
            finish = "cp '\(fixturePath)' \"$2\"\nexit 0\n"
        }
        let body = """
        #!/bin/sh
        pwd > '\(capturePath)/pwd'
        printf '%s\\n' "$@" > '\(capturePath)/args'
        ls -1a > '\(capturePath)/names'
        stat -c %i -- "$1" > '\(capturePath)/inode'
        cp "$1" '\(capturePath)/alias-body'
        \(finish)
        """
        let url = capture.deletingLastPathComponent().appendingPathComponent("fake-mkclean.sh")
        try body.write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
        return url
    }

    private func optimize(
        files: [ScannedFile],
        mkclean: any MkcleanRunning,
        bridge: MkcleanFileBridge = .live,
        freeBytes: Int64? = Int64.max,
        whileRunning: (() -> Void)? = nil
    ) -> [OptimizeEvent] {
        let runner = OptimizeRunner(
            mkclean: mkclean,
            environment: OptimizeEnvironment(
                freeBytes: { _ in freeBytes },
                hasTrash: { _ in false },
                trash: { _ in throw VolumeTrashError.noTrash },
                volumeName: { _ in "PlexMedia" },
                now: { Date() }
            ),
            bridge: bridge
        )
        let log = EventLog()
        let done = expectation(description: "optimize finished")
        runner.run(files: files, originals: .replace) { event in
            if log.append(event) {
                done.fulfill()
            }
        }
        whileRunning?()
        wait(for: [done], timeout: 20)
        return log.copy()
    }

    private func succeeded(_ events: [OptimizeEvent]) -> Bool {
        events.contains { event in
            if case let .finished(optimized, failed, _, _, _) = event { return optimized == 1 && failed == 0 }
            return false
        }
    }

    private func makeFolder(parentName: String) throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("cueflux-sweep-\(UUID().uuidString)")
        let folder = root.appendingPathComponent(parentName, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    private func write(_ data: Data, name: String, in folder: URL) throws -> URL {
        let url = folder.appendingPathComponent(name)
        try data.write(to: url)
        return url
    }

    private func scanned(_ url: URL, size: Int64? = nil) -> ScannedFile {
        let bytes = size ?? Int64((try? Data(contentsOf: url).count) ?? 0)
        return ScannedFile(url: url, name: url.lastPathComponent, relativeFolder: "Movies", size: bytes, status: .end)
    }

    private func staleNames(in directory: URL) -> [String] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        return names.filter(MkcleanAliases.isStaleName)
    }

    private func text(_ url: URL) throws -> String {
        try String(contentsOf: url, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func inode(_ path: String) -> UInt64? {
        var info = stat()
        guard stat(path, &info) == 0 else { return nil }
        return UInt64(info.st_ino)
    }
}

private struct LinkDenied: Error {}

private final class FlagBox: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false

    func mark() {
        lock.lock()
        value = true
        lock.unlock()
    }

    var wasSet: Bool {
        lock.lock()
        defer { lock.unlock() }
        return value
    }
}

private final class CallCounter: MkcleanRunning, @unchecked Sendable {
    private let lock = NSLock()
    private var calls = 0

    var callCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return calls
    }

    func run(
        input: URL,
        output: URL,
        onProgress: @escaping @Sendable (OptimizeProgress) -> Void
    ) throws -> MkcleanRunResult {
        _ = input
        _ = output
        _ = onProgress
        lock.lock()
        calls += 1
        lock.unlock()
        return MkcleanRunResult(status: 0, arguments: [])
    }
}

private final class PauseMkclean: MkcleanRunning, @unchecked Sendable {
    let entered = DispatchSemaphore(value: 0)
    private let gate = DispatchSemaphore(value: 0)

    func release() {
        gate.signal()
    }

    func run(
        input: URL,
        output: URL,
        onProgress: @escaping @Sendable (OptimizeProgress) -> Void
    ) throws -> MkcleanRunResult {
        _ = input
        _ = output
        _ = onProgress
        entered.signal()
        _ = gate.wait(timeout: .now() + 10)
        throw MojaveCancelled()
    }
}

private final class EventLog: @unchecked Sendable {
    private let lock = NSLock()
    private var events: [OptimizeEvent] = []
    private var sawTerminal = false

    func append(_ event: OptimizeEvent) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        events.append(event)
        switch event {
        case .stopped, .finished:
            if sawTerminal { return false }
            sawTerminal = true
            return true
        case .update, .log:
            return false
        }
    }

    func copy() -> [OptimizeEvent] {
        lock.lock()
        defer { lock.unlock() }
        return events
    }
}
