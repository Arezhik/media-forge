import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

/// Locale passed to mkvmerge. A C or POSIX locale can cut a non-ASCII file name.
public enum ToolEnvironment {
    #if canImport(Darwin)
    public static let utf8Locale = "en_US.UTF-8"
    #else
    public static let utf8Locale = "C.UTF-8"
    #endif

    public static func forTools(inheriting inherited: [String: String] = ProcessInfo.processInfo.environment) -> [String: String] {
        var environment = inherited
        environment["LC_ALL"] = utf8Locale
        return environment
    }
}

public struct ToolCommandResult: Equatable, Sendable {
    public var status: Int32
    public var standardOutput: Data
    public var standardError: Data

    public init(status: Int32, standardOutput: Data, standardError: Data) {
        self.status = status
        self.standardOutput = standardOutput
        self.standardError = standardError
    }
}

public enum ToolCommandError: Error, Equatable {
    case couldNotStart
    case cancelled
}

public final class ConversionCancellation: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false
    private var process: Process?

    public init() {}

    public var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelled
    }

    public func cancel() {
        lock.lock()
        cancelled = true
        let process = self.process
        lock.unlock()
        guard let process, process.isRunning else { return }
        let pid = process.processIdentifier
        process.terminate()
        if pid > 0 {
            kill(pid, SIGKILL)
        }
    }

    fileprivate func adopt(_ process: Process) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard !cancelled else { return false }
        self.process = process
        return true
    }

    fileprivate func clearProcess() {
        lock.lock()
        process = nil
        lock.unlock()
    }
}

/// Runs one executable and waits until it exits. A non-zero status is a result, not a throw.
/// Stdout and stderr are drained while the child runs so a full pipe cannot stall it.
public enum ToolCommand {
    public static func run(
        executable: String,
        arguments: [String],
        cancellation: ConversionCancellation? = nil
    ) throws -> ToolCommandResult {
        if cancellation?.isCancelled == true {
            throw ToolCommandError.cancelled
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.environment = ToolEnvironment.forTools()
        process.standardInput = FileHandle.nullDevice
        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe
        guard cancellation?.adopt(process) ?? true else {
            throw ToolCommandError.cancelled
        }
        do {
            try process.run()
        } catch {
            cancellation?.clearProcess()
            throw ToolCommandError.couldNotStart
        }
        if cancellation?.isCancelled == true {
            process.terminate()
            let pid = process.processIdentifier
            if pid > 0 {
                kill(pid, SIGKILL)
            }
        }
        let stdout = PipeReader(stdoutPipe.fileHandleForReading)
        let stderr = PipeReader(stderrPipe.fileHandleForReading)
        let stdoutDone = DispatchSemaphore(value: 0)
        let stderrDone = DispatchSemaphore(value: 0)
        Thread {
            stdout.readToEnd()
            stdoutDone.signal()
        }.start()
        Thread {
            stderr.readToEnd()
            stderrDone.signal()
        }.start()
        process.waitUntilExit()
        stdoutDone.wait()
        stderrDone.wait()
        cancellation?.clearProcess()
        if cancellation?.isCancelled == true {
            throw ToolCommandError.cancelled
        }
        return ToolCommandResult(
            status: process.terminationStatus,
            standardOutput: stdout.data,
            standardError: stderr.data
        )
    }
}

/// `FileHandle` is read from one thread. `readDataToEndOfFile()` is the 10.14 call.
private final class PipeReader {
    private let handle: FileHandle
    private(set) var data = Data()

    init(_ handle: FileHandle) {
        self.handle = handle
    }

    func readToEnd() {
        data = handle.readDataToEndOfFile()
    }
}
