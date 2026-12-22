import Foundation
import MediaCore
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

/// Default-mode mkclean arguments. `--optimize` and `--optimize_nv` are never passed.
/// Quiet stays off so stderr can carry `Progress p/n: x%`. The bundled helper is the Xcode `mkclean` tool target, built with `NDEBUG` defined.
public enum MkcleanInvocation: Sendable {
    public static let forbiddenFlags = ["--optimize", "--optimize_nv"]

    /// `mkclean <in> <tmpOut>`. Both names are relative to the working directory from `launch`.
    public static func arguments(inputPath: String, outputPath: String) -> [String] {
        [inputPath, outputPath]
    }

    /// Parent folder plus the two relative file names.
    /// The folder is the child's working directory, so a non-ASCII parent never appears in argv.
    public static func launch(input: URL, output: URL) -> MkcleanLaunch {
        let folder = input.deletingLastPathComponent()
        let directory = URL(fileURLWithPath: folder.path, isDirectory: true)
        return MkcleanLaunch(
            workingDirectory: directory,
            arguments: arguments(inputPath: input.lastPathComponent, outputPath: output.lastPathComponent)
        )
    }

    public static func containsForbiddenFlag(_ arguments: [String]) -> Bool {
        arguments.contains { argument in
            forbiddenFlags.contains(argument) || argument.hasPrefix("--optimize")
        }
    }
}

/// Where one mkclean process runs, and the relative names it receives.
public struct MkcleanLaunch: Equatable, Sendable {
    public var workingDirectory: URL
    public var arguments: [String]

    public init(workingDirectory: URL, arguments: [String]) {
        self.workingDirectory = workingDirectory
        self.arguments = arguments
    }
}

/// Hidden temp file in the same folder as the source, so the swap is a rename.
/// ASCII file names keep this shape. Non-ASCII names use `CueFluxWorkFiles.tempURL` so argv stays ASCII.
public enum OptimizeTemp {
    public static func fileName(for originalName: String) -> String {
        ".\(originalName).cueflux-tmp.mkv"
    }

    public static func url(beside original: URL) -> URL {
        let folder = original.deletingLastPathComponent()
        return folder.appendingPathComponent(fileName(for: original.lastPathComponent))
    }

    public static func isSameFolder(_ temp: URL, as original: URL) -> Bool {
        temp.deletingLastPathComponent().standardizedFileURL.path
            == original.deletingLastPathComponent().standardizedFileURL.path
    }
}

/// ASCII stand-ins for a non-ASCII file name, and the sweep that drops leftovers after a crash.
///
/// mkclean 0.9.0 decodes argv as ASCII, so a non-ASCII file name has to be a hard link (or a copy)
/// with an ASCII name in the same folder. The parent folder is the working directory and is never an argument.
public enum CueFluxWorkFiles {
    public static func needsInputAlias(_ fileName: String) -> Bool {
        !fileName.unicodeScalars.allSatisfy(\.isASCII)
    }

    public static func inputAliasName(uuid: UUID = UUID()) -> String {
        ".cueflux-\(uuid.uuidString).in.mkv"
    }

    public static func tempAliasName(uuid: UUID = UUID()) -> String {
        ".cueflux-\(uuid.uuidString).cueflux-tmp.mkv"
    }

    /// Same-folder temp. ASCII sources keep `.<name>.cueflux-tmp.mkv`. Non-ASCII sources get an ASCII UUID name.
    public static func tempURL(beside original: URL, uuid: UUID = UUID()) -> URL {
        let folder = original.deletingLastPathComponent()
        if needsInputAlias(original.lastPathComponent) {
            return folder.appendingPathComponent(tempAliasName(uuid: uuid))
        }
        return OptimizeTemp.url(beside: original)
    }

    public static func isInputAliasName(_ name: String) -> Bool {
        matches(name, suffix: ".in.mkv")
    }

    public static func isTempAliasName(_ name: String) -> Bool {
        matches(name, suffix: ".cueflux-tmp.mkv")
    }

    /// `.cueflux-<UUID>.in.mkv` or `.cueflux-<UUID>.cueflux-tmp.mkv`, with a strict 8-4-4-4-12 hex UUID.
    public static func isStaleWorkFileName(_ name: String) -> Bool {
        isInputAliasName(name) || isTempAliasName(name)
    }

    /// Removes matching files in `directory` only. Directories and every other name are left alone.
    @discardableResult
    public static func removeStale(in directory: URL) -> [String] {
        let manager = FileManager.default
        guard let names = try? manager.contentsOfDirectory(atPath: directory.path) else { return [] }
        var removed: [String] = []
        for name in names where isStaleWorkFileName(name) {
            let url = directory.appendingPathComponent(name)
            var isDirectory: ObjCBool = false
            guard manager.fileExists(atPath: url.path, isDirectory: &isDirectory), !isDirectory.boolValue else {
                continue
            }
            do {
                try manager.removeItem(at: url)
                removed.append(name)
            } catch {
                continue
            }
        }
        return removed
    }

    public static func linkItem(at source: URL, to destination: URL) throws {
        try FileManager.default.linkItem(at: source, to: destination)
    }

    public static func copyItem(at source: URL, to destination: URL) throws {
        try FileManager.default.copyItem(at: source, to: destination)
    }

    private static func matches(_ name: String, suffix: String) -> Bool {
        let prefix = ".cueflux-"
        guard name.hasPrefix(prefix), name.hasSuffix(suffix) else { return false }
        let rest = name.dropFirst(prefix.count)
        guard rest.count > suffix.count else { return false }
        return isCanonicalUUID(rest.dropLast(suffix.count))
    }

    private static func isCanonicalUUID(_ text: Substring) -> Bool {
        let parts = text.split(separator: "-", omittingEmptySubsequences: false)
        let lengths = [8, 4, 4, 4, 12]
        guard parts.count == lengths.count else { return false }
        for (part, length) in zip(parts, lengths) {
            guard part.count == length else { return false }
            for character in part where !isHex(character) {
                return false
            }
        }
        return true
    }

    private static func isHex(_ character: Character) -> Bool {
        switch character {
        case "0"..."9", "a"..."f", "A"..."F":
            return true
        default:
            return false
        }
    }
}

/// Alias and temp for the file mkclean is running. Quit deletes them if the run is torn down first.
public final class OptimizeRunCleanup: @unchecked Sendable {
    private let lock = NSLock()
    private var aliasPath: String?
    private var tempPath: String?

    public init() {}

    func track(alias: URL?, temp: URL) {
        lock.lock()
        aliasPath = alias?.path
        tempPath = temp.path
        lock.unlock()
    }

    func untrack() {
        lock.lock()
        aliasPath = nil
        tempPath = nil
        lock.unlock()
    }

    /// Deletes the tracked alias and temp. A path already renamed into place is simply missing.
    public func removeTrackedFiles() {
        let alias: String?
        let temp: String?
        lock.lock()
        alias = aliasPath
        temp = tempPath
        aliasPath = nil
        tempPath = nil
        lock.unlock()
        if let alias {
            try? FileManager.default.removeItem(atPath: alias)
        }
        if let temp {
            try? FileManager.default.removeItem(atPath: temp)
        }
    }
}

public struct MkcleanRunResult: Equatable, Sendable {
    public var status: Int32
    public var arguments: [String]

    public init(status: Int32, arguments: [String]) {
        self.status = status
        self.arguments = arguments
    }
}

/// One parsed `Progress p/n: x%` update. `fraction` is the whole file, not one pass.
public struct OptimizeProgress: Equatable, Sendable {
    public var pass: Int
    public var passCount: Int
    public var percent: Int
    /// `((pass - 1) + percent/100) / passCount`, already clamped. The row bar uses this.
    public var fraction: Double

    /// Whole job, rounded. 100 only when the last pass itself is at 100%.
    public var overallPercent: Int {
        guard passCount > 0 else { return 0 }
        let raw = (Double((pass - 1) * 100 + percent) / Double(passCount)).rounded()
        let clamped = min(100, max(0, Int(raw)))
        if clamped == 100, !(pass == passCount && percent == 100) {
            return 99
        }
        return clamped
    }

    public init(pass: Int, passCount: Int, percent: Int, fraction: Double) {
        self.pass = pass
        self.passCount = passCount
        self.percent = percent
        self.fraction = fraction
    }

    /// Row label while mkclean is running. Verifying does not use this.
    public var rowLabel: String {
        "Pass \(pass) of \(passCount) · \(overallPercent)%"
    }
}

/// Runs mkclean in `input`'s parent directory. Arguments are the relative file names, never absolute paths.
/// Tests inject a fake. The app uses `ProcessMkcleanRunner`.
public protocol MkcleanRunning: Sendable {
    func run(
        input: URL,
        output: URL,
        onProgress: @escaping @Sendable (OptimizeProgress) -> Void
    ) async throws -> MkcleanRunResult
}

/// Parses mkclean's `Progress p/n: x%` lines. Other stderr (`Optimizing...`, `Remuxing...`) is ignored.
public enum MkcleanProgressParser {
    public static func parse(line: String) -> OptimizeProgress? {
        let text = line.trimmingCharacters(in: .whitespacesAndNewlines)
        let prefix = "Progress "
        guard text.hasPrefix(prefix) else { return nil }
        let body = text.dropFirst(prefix.count)
        guard let slash = body.firstIndex(of: "/") else { return nil }
        guard let pass = Int(body[..<slash]) else { return nil }
        let afterSlash = body.index(after: slash)
        guard afterSlash < body.endIndex else { return nil }
        guard let colon = body[afterSlash...].firstIndex(of: ":") else { return nil }
        guard let count = Int(body[afterSlash..<colon]), count > 0 else { return nil }
        let afterColon = body.index(after: colon)
        let percentBody = body[afterColon...].trimmingCharacters(in: .whitespaces)
        guard percentBody.last == "%" else { return nil }
        let digits = percentBody.dropLast().trimmingCharacters(in: .whitespaces)
        guard !digits.isEmpty, digits.allSatisfy(isASCIIDigit), let rawPercent = Int(digits) else { return nil }
        let percent = min(100, max(0, rawPercent))
        let clampedPass = min(count, max(1, pass))
        let fraction = (Double(clampedPass - 1) + Double(percent) / 100) / Double(count)
        return OptimizeProgress(pass: clampedPass, passCount: count, percent: percent, fraction: fraction)
    }

    private static func isASCIIDigit(_ character: Character) -> Bool {
        character >= "0" && character <= "9"
    }
}

/// Splits stderr on newline characters, including the `\r\n` grapheme, and keeps a partial token for the next read.
public struct MkcleanProgressBuffer: Equatable, Sendable {
    public private(set) var remainder: String

    public init() {
        remainder = ""
    }

    public mutating func append(_ chunk: String) -> [OptimizeProgress] {
        remainder.append(chunk)
        var updates: [OptimizeProgress] = []
        var line = ""
        for character in remainder {
            // `\r\n` is one Character. `== "\r"` and `== "\n"` both miss it.
            if character.isNewline {
                if let progress = MkcleanProgressParser.parse(line: line) {
                    updates.append(progress)
                }
                line = ""
            } else {
                line.append(character)
            }
        }
        remainder = line
        return updates
    }

    /// Parses a last line that arrived without a trailing CR or LF.
    public mutating func finish() -> [OptimizeProgress] {
        let line = remainder
        remainder = ""
        guard let progress = MkcleanProgressParser.parse(line: line) else { return [] }
        return [progress]
    }
}

/// Bundled `Contents/Helpers/mkclean`, or an injected path in tests and on Linux.
public enum MkcleanLocation {
    public static func bundledPath(bundleURL: URL, fileExists: (String) -> Bool) -> String? {
        let helper = bundleURL.appendingPathComponent("Contents/Helpers/mkclean").path
        if fileExists(helper) { return helper }
        return nil
    }
}

/// Launches the mkclean binary. Cancelling the task terminates the process.
/// Kills the in-flight mkclean process. The optimize collector keeps running and receives the stop.
public final class MkcleanControl: @unchecked Sendable {
    private let lock = NSLock()
    private var current: MkcleanProcess?

    public init() {}

    func adopt(_ process: MkcleanProcess) {
        lock.lock()
        current = process
        lock.unlock()
    }

    func clear(_ process: MkcleanProcess) {
        lock.lock()
        if current === process { current = nil }
        lock.unlock()
    }

    public func cancel() {
        lock.lock()
        let process = current
        lock.unlock()
        process?.cancel()
    }
}

/// Limits for one mkclean run. `stall` is a no-output limit, not wall clock, so long files are not stopped while mkclean keeps printing.
public struct MkcleanTimeouts: Equatable, Sendable {
    /// Stop mkclean when it writes nothing (progress or other output) for this many seconds.
    public var stall: TimeInterval
    /// After mkclean exits, wait at most this many seconds for each output pipe to reach end of file.
    public var drain: TimeInterval

    public init(stall: TimeInterval = 600, drain: TimeInterval = 30) {
        self.stall = stall
        self.drain = drain
    }
}

/// mkclean was stopped because it wrote nothing for `MkcleanTimeouts.stall`.
public struct MkcleanStalled: Error, Equatable, Sendable {
    public init() {}
}

public struct ProcessMkcleanRunner: MkcleanRunning, Sendable {
    public var executable: String
    public var control: MkcleanControl
    public var timeouts: MkcleanTimeouts

    public init(
        executable: String,
        control: MkcleanControl = MkcleanControl(),
        timeouts: MkcleanTimeouts = MkcleanTimeouts()
    ) {
        self.executable = executable
        self.control = control
        self.timeouts = timeouts
    }

    public static func arguments(input: URL, output: URL) -> [String] {
        let arguments = MkcleanInvocation.launch(input: input, output: output).arguments
        precondition(!MkcleanInvocation.containsForbiddenFlag(arguments))
        return arguments
    }

    public static func workingDirectory(input: URL, output: URL) -> URL {
        MkcleanInvocation.launch(input: input, output: output).workingDirectory
    }

    public func run(
        input: URL,
        output: URL,
        onProgress: @escaping @Sendable (OptimizeProgress) -> Void
    ) async throws -> MkcleanRunResult {
        let launch = MkcleanInvocation.launch(input: input, output: output)
        precondition(!MkcleanInvocation.containsForbiddenFlag(launch.arguments))
        let executable = self.executable
        return try await MkcleanProcess.run(
            executable: executable,
            arguments: launch.arguments,
            workingDirectory: launch.workingDirectory,
            onProgress: onProgress,
            control: control,
            timeouts: timeouts
        )
    }
}

/// Owns one `Process` so cancel can kill it from another task.
final class MkcleanProcess: @unchecked Sendable {
    private let lock = NSLock()
    private var process: Process?
    private var cancelled = false
    private var groupPid: Int32 = 0

    static func run(
        executable: String,
        arguments: [String],
        workingDirectory: URL,
        onProgress: @escaping @Sendable (OptimizeProgress) -> Void,
        control: MkcleanControl? = nil,
        timeouts: MkcleanTimeouts = MkcleanTimeouts()
    ) async throws -> MkcleanRunResult {
        let runner = MkcleanProcess()
        control?.adopt(runner)
        defer { control?.clear(runner) }
        return try await withTaskCancellationHandler {
            try await runner.start(
                executable: executable,
                arguments: arguments,
                workingDirectory: workingDirectory,
                onProgress: onProgress,
                timeouts: timeouts
            )
        } onCancel: {
            runner.cancel()
        }
    }

    func cancel() {
        lock.lock()
        cancelled = true
        let process = self.process
        lock.unlock()
        guard let process else { return }
        stop(process)
    }

    private func start(
        executable: String,
        arguments: [String],
        workingDirectory: URL,
        onProgress: @escaping @Sendable (OptimizeProgress) -> Void,
        timeouts: MkcleanTimeouts
    ) async throws -> MkcleanRunResult {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<MkcleanRunResult, Error>) in
            let box = MkcleanResumeBox(continuation)
            DispatchQueue.global(qos: .userInitiated).async {
                let result = Result {
                    try self.blocking(
                        executable: executable,
                        arguments: arguments,
                        workingDirectory: workingDirectory,
                        onProgress: onProgress,
                        timeouts: timeouts
                    )
                }
                box.resume(result)
            }
        }
    }

    private var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelled
    }

    private func adopt(_ process: Process) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if cancelled { return false }
        self.process = process
        return true
    }

    /// Stops mkclean and any children it started: SIGTERM to the process group, then SIGKILL shortly after.
    /// Falls back to the direct pid when the group could not be set up.
    private func stop(_ process: Process) {
        lock.lock()
        let group = groupPid
        lock.unlock()
        let direct = process.processIdentifier
        let target: Int32 = group > 0 ? -group : direct
        guard target != 0 else { return }
        kill(target, SIGTERM)
        if process.isRunning { process.terminate() }
        DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + 0.2) {
            kill(target, SIGKILL)
        }
    }

    private func forget() {
        lock.lock()
        process = nil
        lock.unlock()
    }

    private func blocking(
        executable: String,
        arguments: [String],
        workingDirectory: URL,
        onProgress: @escaping @Sendable (OptimizeProgress) -> Void,
        timeouts: MkcleanTimeouts
    ) throws -> MkcleanRunResult {
        if isCancelled { throw CancellationError() }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        // The kernel gets the directory itself. mkclean's ASCII argv decoder never sees the parent path.
        process.currentDirectoryURL = workingDirectory
        process.environment = ToolEnvironment.forTools()
        process.standardInput = FileHandle.nullDevice
        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe
        guard adopt(process) else { throw CancellationError() }
        do {
            try process.run()
        } catch {
            forget()
            throw ToolFailure.couldNotStart((executable as NSString).lastPathComponent)
        }
        let launched = process.processIdentifier
        // Foundation may already make the child a group leader; setpgid then fails with EACCES.
        if launched > 0, getpgid(launched) == launched || setpgid(launched, launched) == 0 {
            lock.lock()
            groupPid = launched
            lock.unlock()
        }
        if isCancelled { stop(process) }
        let collector = MkcleanOutputCollector(
            stdout: stdoutPipe.fileHandleForReading,
            stderr: stderrPipe.fileHandleForReading,
            onProgress: onProgress
        )
        let stalled = collector.readUntilExit(process, timeouts: timeouts) { [self] in
            self.stop(process)
        }
        let status = process.terminationStatus
        forget()
        if isCancelled { throw CancellationError() }   // Stop wins over a simultaneous stall
        if stalled { throw MkcleanStalled() }
        return MkcleanRunResult(status: status, arguments: arguments)
    }
}

/// Reads both pipes while mkclean runs. Progress lines are on stderr and may be split across reads.
final class MkcleanOutputCollector: @unchecked Sendable {
    private let stdout: FileHandle
    private let stderr: FileHandle
    private let onProgress: @Sendable (OptimizeProgress) -> Void
    private let lock = NSLock()
    private var lastOutput = Date()
    private var exited = false
    private var stalled = false

    init(
        stdout: FileHandle,
        stderr: FileHandle,
        onProgress: @escaping @Sendable (OptimizeProgress) -> Void
    ) {
        self.stdout = stdout
        self.stderr = stderr
        self.onProgress = onProgress
    }

    private func noteOutput() {
        lock.lock()
        lastOutput = Date()
        lock.unlock()
    }

    func readUntilExit(
        _ process: Process,
        timeouts: MkcleanTimeouts = MkcleanTimeouts(),
        onStall: @escaping () -> Void = {}
    ) -> Bool {
        noteOutput()
        let stdoutGroup = DispatchGroup()
        stdoutGroup.enter()
        DispatchQueue.global(qos: .utility).async {
            self.drain(self.stdout, parseProgress: false)
            stdoutGroup.leave()
        }
        let stderrGroup = DispatchGroup()
        stderrGroup.enter()
        DispatchQueue.global(qos: .utility).async {
            self.drain(self.stderr, parseProgress: true)
            stderrGroup.leave()
        }
        let tick = max(0.05, min(1.0, timeouts.stall / 4))
        // The stall hook closes over the live Process. The box keeps that closure off the watchdog's Sendable thread.
        let hook = MkcleanStallHook(onStall)
        let watchdog = Thread {
            while true {
                Thread.sleep(forTimeInterval: tick)
                self.lock.lock()
                if self.exited {
                    self.lock.unlock()
                    return
                }
                if Date().timeIntervalSince(self.lastOutput) >= timeouts.stall {
                    self.stalled = true
                }
                let hit = self.stalled
                self.lock.unlock()
                if hit {
                    hook.fire()
                    return
                }
            }
        }
        watchdog.start()
        process.waitUntilExit()
        lock.lock()
        exited = true
        let wasStalled = stalled
        lock.unlock()
        _ = stdoutGroup.wait(timeout: .now() + timeouts.drain)
        _ = stderrGroup.wait(timeout: .now() + timeouts.drain)
        return wasStalled
    }

    private func drain(_ handle: FileHandle, parseProgress: Bool) {
        var buffer = MkcleanProgressBuffer()
        while true {
            let chunk = handle.availableData
            if chunk.isEmpty { break }
            noteOutput()
            guard parseProgress else { continue }
            let text = String(data: chunk, encoding: .utf8) ?? ""
            guard !text.isEmpty else { continue }
            for update in buffer.append(text) {
                onProgress(update)
            }
        }
        guard parseProgress else { return }
        for update in buffer.finish() {
            onProgress(update)
        }
    }
}

/// Holds the stall callback so the watchdog thread can run it without a Sendable closure capturing `Process`.
private final class MkcleanStallHook: @unchecked Sendable {
    private let action: () -> Void

    init(_ action: @escaping () -> Void) {
        self.action = action
    }

    func fire() {
        action()
    }
}

private final class MkcleanResumeBox<T: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<T, Error>?

    init(_ continuation: CheckedContinuation<T, Error>) {
        self.continuation = continuation
    }

    func resume(_ result: Result<T, Error>) {
        lock.lock()
        let continuation = self.continuation
        self.continuation = nil
        lock.unlock()
        continuation?.resume(with: result)
    }
}
