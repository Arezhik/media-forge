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
/// The bundled helper is the Xcode `mkclean` tool target, built with `NDEBUG` defined.
public enum MkcleanInvocation: Sendable {
    public static let quietFlag = "--quiet"
    public static let forbiddenFlags = ["--optimize", "--optimize_nv"]

    /// `mkclean --quiet <in> <tmpOut>`.
    public static func arguments(inputPath: String, outputPath: String) -> [String] {
        [quietFlag, inputPath, outputPath]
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

/// Runs mkclean. Tests inject a closure. The app uses `ProcessMkcleanRunner`.
public protocol MkcleanRunning: Sendable {
    func run(
        input: URL,
        output: URL,
        onProgress: @escaping @Sendable (Int?) -> Void
    ) async throws -> MkcleanRunResult
}

/// Pulls the last `N%` out of mkclean's output. Missing output stays indeterminate.
public enum MkcleanProgressParser {
    public static func percent(in text: String) -> Int? {
        var latest: Int?
        var digits = ""
        for character in text {
            if character.isNumber {
                digits.append(character)
                if digits.count > 3 { digits = String(digits.suffix(3)) }
            } else if character == "%", let value = Int(digits), (0...100).contains(value) {
                latest = value
                digits = ""
            } else {
                digits = ""
            }
        }
        return latest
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

public struct ProcessMkcleanRunner: MkcleanRunning, Sendable {
    public var executable: String
    public var control: MkcleanControl

    public init(executable: String, control: MkcleanControl = MkcleanControl()) {
        self.executable = executable
        self.control = control
    }

    public static func arguments(input: URL, output: URL) -> [String] {
        let arguments = MkcleanInvocation.arguments(inputPath: input.path, outputPath: output.path)
        precondition(!MkcleanInvocation.containsForbiddenFlag(arguments))
        return arguments
    }

    public func run(
        input: URL,
        output: URL,
        onProgress: @escaping @Sendable (Int?) -> Void
    ) async throws -> MkcleanRunResult {
        let arguments = Self.arguments(input: input, output: output)
        let executable = self.executable
        return try await MkcleanProcess.run(
            executable: executable,
            arguments: arguments,
            onProgress: onProgress,
            control: control
        )
    }
}

/// Owns one `Process` so cancel can kill it from another task.
final class MkcleanProcess: @unchecked Sendable {
    private let lock = NSLock()
    private var process: Process?
    private var cancelled = false

    static func run(
        executable: String,
        arguments: [String],
        onProgress: @escaping @Sendable (Int?) -> Void,
        control: MkcleanControl? = nil
    ) async throws -> MkcleanRunResult {
        let runner = MkcleanProcess()
        control?.adopt(runner)
        defer { control?.clear(runner) }
        return try await withTaskCancellationHandler {
            try await runner.start(executable: executable, arguments: arguments, onProgress: onProgress)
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
        onProgress: @escaping @Sendable (Int?) -> Void
    ) async throws -> MkcleanRunResult {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<MkcleanRunResult, Error>) in
            let box = MkcleanResumeBox(continuation)
            DispatchQueue.global(qos: .userInitiated).async {
                let result = Result {
                    try self.blocking(executable: executable, arguments: arguments, onProgress: onProgress)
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

    private func stop(_ process: Process) {
        guard process.isRunning else { return }
        let pid = process.processIdentifier
        process.terminate()
        if pid > 0 {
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
        onProgress: @escaping @Sendable (Int?) -> Void
    ) throws -> MkcleanRunResult {
        if isCancelled { throw CancellationError() }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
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
        if isCancelled { stop(process) }
        let collector = MkcleanOutputCollector(
            stdout: stdoutPipe.fileHandleForReading,
            stderr: stderrPipe.fileHandleForReading,
            onProgress: onProgress
        )
        collector.readUntilExit(process)
        let status = process.terminationStatus
        forget()
        if isCancelled { throw CancellationError() }
        return MkcleanRunResult(status: status, arguments: arguments)
    }
}

/// Reads both pipes while mkclean runs and reports the latest percent.
final class MkcleanOutputCollector: @unchecked Sendable {
    private let stdout: FileHandle
    private let stderr: FileHandle
    private let onProgress: @Sendable (Int?) -> Void
    private let lock = NSLock()
    private var buffer = ""

    init(stdout: FileHandle, stderr: FileHandle, onProgress: @escaping @Sendable (Int?) -> Void) {
        self.stdout = stdout
        self.stderr = stderr
        self.onProgress = onProgress
    }

    func readUntilExit(_ process: Process) {
        let group = DispatchGroup()
        group.enter()
        DispatchQueue.global(qos: .utility).async {
            self.drain(self.stdout)
            group.leave()
        }
        group.enter()
        DispatchQueue.global(qos: .utility).async {
            self.drain(self.stderr)
            group.leave()
        }
        process.waitUntilExit()
        group.wait()
    }

    private func drain(_ handle: FileHandle) {
        while true {
            let chunk: Data
            do {
                guard let read = try handle.read(upToCount: 4096), !read.isEmpty else { break }
                chunk = read
            } catch {
                break
            }
            let text = String(data: chunk, encoding: .utf8) ?? ""
            lock.lock()
            buffer.append(text)
            if buffer.count > 8_000 {
                buffer = String(buffer.suffix(2_000))
            }
            let snapshot = buffer
            lock.unlock()
            if let percent = MkcleanProgressParser.percent(in: snapshot) {
                onProgress(percent)
            }
        }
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
