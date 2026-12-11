import Foundation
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

    /// `mkclean <in> <tmpOut>`.
    public static func arguments(inputPath: String, outputPath: String) -> [String] {
        [inputPath, outputPath]
    }

    public static func containsForbiddenFlag(_ arguments: [String]) -> Bool {
        arguments.contains { argument in
            forbiddenFlags.contains(argument) || argument.hasPrefix("--optimize")
        }
    }
}

/// Hidden temp file in the same folder as the source, so the swap is a rename.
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

/// Runs mkclean. Tests inject a closure. The app uses `ProcessMkcleanRunner`.
public protocol MkcleanRunning: Sendable {
    func run(
        input: URL,
        output: URL,
        onProgress: @escaping @Sendable (OptimizeProgress) -> Void
    ) throws -> MkcleanRunResult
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

/// Limits for one mkclean run. `stall` is a no-output limit, not a wall-clock limit, so long files are not killed.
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

    public init(executable: String, control: MkcleanControl = MkcleanControl(), timeouts: MkcleanTimeouts = MkcleanTimeouts()) {
        self.executable = executable
        self.control = control
        self.timeouts = timeouts
    }

    public static func arguments(input: URL, output: URL) -> [String] {
        let arguments = MkcleanInvocation.arguments(inputPath: input.path, outputPath: output.path)
        precondition(!MkcleanInvocation.containsForbiddenFlag(arguments))
        return arguments
    }

    public func run(
        input: URL,
        output: URL,
        onProgress: @escaping @Sendable (OptimizeProgress) -> Void
    ) throws -> MkcleanRunResult {
        let arguments = Self.arguments(input: input, output: output)
        return try MkcleanProcess.run(
            executable: executable,
            arguments: arguments,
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
    /// Process-group id of the launched child. `stop` signals this group so grandchildren
    /// (for example `sleep` under `/bin/sh`) die with the direct child and release the pipes.
    private var groupPid: Int32 = 0

    static func run(
        executable: String,
        arguments: [String],
        onProgress: @escaping @Sendable (OptimizeProgress) -> Void,
        control: MkcleanControl? = nil,
        timeouts: MkcleanTimeouts = MkcleanTimeouts()
    ) throws -> MkcleanRunResult {
        let runner = MkcleanProcess()
        control?.adopt(runner)
        defer { control?.clear(runner) }
        return try runner.blocking(executable: executable, arguments: arguments, onProgress: onProgress, timeouts: timeouts)
    }

    func cancel() {
        lock.lock()
        cancelled = true
        let process = self.process
        lock.unlock()
        guard let process else { return }
        stop(process)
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

    private func stop(_ process: Process) {
        lock.lock()
        let remembered = groupPid
        lock.unlock()
        let direct = process.processIdentifier
        let pid: Int32 = remembered > 0 ? remembered : direct
        if pid > 0 {
            kill(-pid, SIGTERM)
        }
        if process.isRunning {
            process.terminate()
        }
        if pid > 0 {
            Thread.sleep(forTimeInterval: 0.2)
            kill(-pid, SIGKILL)
            kill(pid, SIGKILL)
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
        onProgress: @escaping @Sendable (OptimizeProgress) -> Void,
        timeouts: MkcleanTimeouts
    ) throws -> MkcleanRunResult {
        if isCancelled { throw MojaveCancelled() }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.environment = ToolEnvironment.forTools()
        process.standardInput = FileHandle.nullDevice
        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe
        guard adopt(process) else { throw MojaveCancelled() }
        do {
            try process.run()
        let launched = process.processIdentifier
        if launched > 0 {
            _ = setpgid(launched, launched)
            lock.lock()
            groupPid = launched
            lock.unlock()
        }
        } catch {
            forget()
            throw ToolFailure.couldNotStart((executable as NSString).lastPathComponent)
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
        if isCancelled { throw MojaveCancelled() }
        if stalled { throw MkcleanStalled() }
        return MkcleanRunResult(status: status, arguments: arguments)
    }
}

/// Reads both pipes while mkclean runs. Progress lines are on stderr and may be split across reads.
final class MkcleanOutputCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var lastOutput = Date()
    private var exited = false
    private var stalled = false
    private let stdout: FileHandle
    private let stderr: FileHandle
    private let onProgress: @Sendable (OptimizeProgress) -> Void

    init(
        stdout: FileHandle,
        stderr: FileHandle,
        onProgress: @escaping @Sendable (OptimizeProgress) -> Void
    ) {
        self.stdout = stdout
        self.stderr = stderr
        self.onProgress = onProgress
    }

    /// Returns true when the stall watchdog stopped mkclean.
    func readUntilExit(
        _ process: Process,
        timeouts: MkcleanTimeouts = MkcleanTimeouts(),
        onStall: @escaping () -> Void = {}
    ) -> Bool {
        let stdoutDone = DispatchSemaphore(value: 0)
        let stderrDone = DispatchSemaphore(value: 0)
        noteOutput()
        Thread {
            self.drain(self.stdout, parseProgress: false)
            stdoutDone.signal()
        }.start()
        Thread {
            self.drain(self.stderr, parseProgress: true)
            stderrDone.signal()
        }.start()
        Thread {
            let tick = max(0.05, min(1.0, timeouts.stall / 4))
            while true {
                Thread.sleep(forTimeInterval: tick)
                self.lock.lock()
                let done = self.exited
                if !done && Date().timeIntervalSince(self.lastOutput) >= timeouts.stall {
                    self.stalled = true
                }
                let hit = self.stalled
                self.lock.unlock()
                if done { return }
                if hit {
                    onStall()
                    return
                }
            }
        }.start()
        process.waitUntilExit()
        lock.lock()
        exited = true
        let wasStalled = stalled
        lock.unlock()
        _ = stdoutDone.wait(timeout: .now() + timeouts.drain)
        _ = stderrDone.wait(timeout: .now() + timeouts.drain)
        return wasStalled
    }

    private func noteOutput() {
        lock.lock()
        lastOutput = Date()
        lock.unlock()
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


