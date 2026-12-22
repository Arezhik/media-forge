import Foundation
import MediaCore
import MKVTemperCore
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

/// Which bundled tool a repair process is. Selects the progress parser.
enum RepairExecutableKind: Sendable, Equatable {
    case mkclean
    case mkvmerge
    case mkvalidator
}

struct RepairProcessProgress: Sendable, Equatable {
    var progress: Double?
    var standardOutput: String
    var standardError: String
    var combined: String
}

struct RepairProcessResult: Sendable, Equatable {
    var status: Int32
    var standardOutput: String
    var standardError: String
    var combined: String
    var cancelled: Bool
}

/// One repair-tool process. `RepairCoordinator` depends on this so a test can substitute a fake.
protocol RepairProcessRunning: AnyObject, Sendable {
    func run(
        executable: String,
        arguments: [String],
        workDirectoryURL: URL,
        tool: RepairExecutableKind,
        onProgress: @escaping @Sendable (RepairProcessProgress) -> Void
    ) async throws -> RepairProcessResult

    func cancel()
}

/// Hard link, or a copy when the link cannot be created (another volume).
enum RepairLinkKind: Sendable, Equatable {
    case hardLink
    case copy
}

enum RepairFileOps {
    /// Removes `.mkvtemper-*.mkv` names only. User media is never matched by `isOwnedWorkFile`.
    static func sweepOwnedWorkFiles(at directoryPath: String) {
        let fileManager = FileManager.default
        guard let names = try? fileManager.contentsOfDirectory(atPath: directoryPath) else { return }
        for name in names where RepairWorkFiles.isOwnedWorkFile(name) {
            try? fileManager.removeItem(atPath: joined(directoryPath, name))
        }
    }

    static func removeIfOwned(at path: String) {
        let name = URL(fileURLWithPath: path).lastPathComponent
        guard RepairWorkFiles.isOwnedWorkFile(name) else { return }
        try? FileManager.default.removeItem(atPath: path)
    }

    static func linkOrCopy(from sourcePath: String, to destinationPath: String) throws -> RepairLinkKind {
        let fileManager = FileManager.default
        if fileManager.fileExists(atPath: destinationPath) {
            removeIfOwned(at: destinationPath)
        }
        do {
            try fileManager.linkItem(atPath: sourcePath, toPath: destinationPath)
            return .hardLink
        } catch {
            try fileManager.copyItem(atPath: sourcePath, toPath: destinationPath)
            return .copy
        }
    }

    static func joined(_ directory: String, _ name: String) -> String {
        if directory == "/" {
            return "/" + name
        }
        var directory = directory
        while directory.count > 1 && directory.hasSuffix("/") {
            directory.removeLast()
        }
        return directory + "/" + name
    }
}

/// Scan Mode mkvalidator launch. Non-ASCII paths run through an ASCII temp alias.
enum RepairValidatorLaunch {
    static func run(executable: String, inputPath: String) async throws -> ToolCommandResult {
        let path = String(inputPath)
        guard RepairWorkFiles.needsAlias(forPath: path) else {
            let arguments = ValidatorArguments.build(inputPath: path)
            return try await ToolCommand.run(executable: executable, arguments: arguments)
        }
        let directory = FileManager.default.temporaryDirectory
        RepairFileOps.sweepOwnedWorkFiles(at: directory.path)
        let aliasName = "\(RepairWorkFiles.prefix)\(UUID().uuidString).in.mkv"
        let aliasPath = RepairFileOps.joined(directory.path, aliasName)
        try RepairFileOps.linkOrCopy(from: path, to: aliasPath)
        let runner = RepairRunner()
        do {
            let result = try await withTaskCancellationHandler {
                try await runner.run(
                    executable: executable,
                    arguments: RepairWorkFiles.validatorArguments(forFilename: aliasName),
                    workDirectoryURL: directory,
                    tool: .mkvalidator,
                    onProgress: { _ in }
                )
            } onCancel: {
                runner.cancel()
            }
            cleanupAlias(aliasPath, directory: directory)
            if result.cancelled {
                throw CancellationError()
            }
            return ToolCommandResult(
                status: result.status,
                standardOutput: Data(result.standardOutput.utf8),
                standardError: Data(result.standardError.utf8)
            )
        } catch {
            cleanupAlias(aliasPath, directory: directory)
            throw error
        }
    }

    private static func cleanupAlias(_ aliasPath: String, directory: URL) {
        RepairFileOps.removeIfOwned(at: aliasPath)
        RepairFileOps.sweepOwnedWorkFiles(at: directory.path)
    }
}

/// mkclean, mkvmerge, and mkvalidator for repairs. Not `ToolCommand`: repairs need a work
/// directory, streamed progress, and a process-group cancel (SIGTERM, 2s, SIGKILL).
final class RepairRunner: RepairProcessRunning, @unchecked Sendable {
    private let lock = NSLock()
    private var process: Process?
    private var groupPid: Int32 = 0
    private var cancelled = false
    private var killWork: DispatchWorkItem?

    func cancel() {
        lock.lock()
        cancelled = true
        let process = self.process
        lock.unlock()
        guard let process else { return }
        stop(process)
    }

    func run(
        executable: String,
        arguments: [String],
        workDirectoryURL: URL,
        tool: RepairExecutableKind,
        onProgress: @escaping @Sendable (RepairProcessProgress) -> Void
    ) async throws -> RepairProcessResult {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                let box = RepairResumeBox(continuation)
                DispatchQueue.global(qos: .userInitiated).async {
                    let result = Result {
                        try self.blocking(
                            executable: executable,
                            arguments: arguments,
                            workDirectoryURL: workDirectoryURL,
                            tool: tool,
                            onProgress: onProgress
                        )
                    }
                    box.resume(result)
                }
            }
        } onCancel: {
            self.cancel()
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

    /// SIGTERM to the process group, then SIGKILL if it is still alive after two seconds.
    private func stop(_ process: Process) {
        lock.lock()
        let group = groupPid
        killWork?.cancel()
        lock.unlock()
        let direct = process.processIdentifier
        let target: Int32 = group > 0 ? -group : direct
        guard target != 0 else { return }
        _ = kill(target, SIGTERM)
        if process.isRunning {
            process.terminate()
        }
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.lock.lock()
            let current = self.process
            let still = current?.processIdentifier == direct && current?.isRunning == true
            self.lock.unlock()
            guard still else { return }
            _ = kill(target, SIGKILL)
        }
        lock.lock()
        killWork = work
        lock.unlock()
        DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + 2, execute: work)
    }

    private func forget() {
        lock.lock()
        killWork?.cancel()
        killWork = nil
        process = nil
        groupPid = 0
        lock.unlock()
    }

    private func blocking(
        executable: String,
        arguments: [String],
        workDirectoryURL: URL,
        tool: RepairExecutableKind,
        onProgress: @escaping @Sendable (RepairProcessProgress) -> Void
    ) throws -> RepairProcessResult {
        if isCancelled {
            return RepairProcessResult(
                status: -1,
                standardOutput: "",
                standardError: "",
                combined: "",
                cancelled: true
            )
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.currentDirectoryURL = workDirectoryURL
        process.environment = ToolEnvironment.forTools()
        process.standardInput = FileHandle.nullDevice
        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe
        guard adopt(process) else {
            return RepairProcessResult(
                status: -1,
                standardOutput: "",
                standardError: "",
                combined: "",
                cancelled: true
            )
        }
        do {
            try process.run()
        } catch {
            forget()
            throw ToolFailure.couldNotStart(URL(fileURLWithPath: executable).lastPathComponent)
        }
        let launched = process.processIdentifier
        // Foundation may already make the child a group leader; setpgid then fails with EACCES.
        if launched > 0, getpgid(launched) == launched || setpgid(launched, launched) == 0 {
            lock.lock()
            groupPid = launched
            lock.unlock()
        }
        if isCancelled {
            stop(process)
        }
        let buffer = RepairOutputBuffer(tool: tool, onProgress: onProgress)
        let group = DispatchGroup()
        group.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            buffer.drain(stdoutPipe.fileHandleForReading, stream: .stdout)
            group.leave()
        }
        group.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            buffer.drain(stderrPipe.fileHandleForReading, stream: .stderr)
            group.leave()
        }
        process.waitUntilExit()
        group.wait()
        let status = process.terminationStatus
        let cancelled = isCancelled
        forget()
        let output = buffer.snapshot()
        return RepairProcessResult(
            status: status,
            standardOutput: output.standardOutput,
            standardError: output.standardError,
            combined: output.combined,
            cancelled: cancelled
        )
    }
}

private enum RepairStream {
    case stdout
    case stderr
}

private final class RepairOutputBuffer: @unchecked Sendable {
    private let lock = NSLock()
    private var stdout = Data()
    private var stderr = Data()
    private let tool: RepairExecutableKind
    private let onProgress: @Sendable (RepairProcessProgress) -> Void

    init(tool: RepairExecutableKind, onProgress: @escaping @Sendable (RepairProcessProgress) -> Void) {
        self.tool = tool
        self.onProgress = onProgress
    }

    func drain(_ handle: FileHandle, stream: RepairStream) {
        while true {
            let chunk = handle.availableData
            if chunk.isEmpty { break }
            append(chunk, stream: stream)
        }
    }

    func snapshot() -> RepairProcessProgress {
        lock.lock()
        let stdout = self.stdout
        let stderr = self.stderr
        lock.unlock()
        return progress(stdout: stdout, stderr: stderr)
    }

    private func append(_ chunk: Data, stream: RepairStream) {
        lock.lock()
        switch stream {
        case .stdout:
            stdout.append(chunk)
        case .stderr:
            stderr.append(chunk)
        }
        let stdout = self.stdout
        let stderr = self.stderr
        lock.unlock()
        onProgress(progress(stdout: stdout, stderr: stderr))
    }

    private func progress(stdout: Data, stderr: Data) -> RepairProcessProgress {
        let out = RepairText.decode(stdout)
        let err = RepairText.decode(stderr)
        return RepairProcessProgress(
            progress: RepairText.fraction(tool: tool, stdout: out, stderr: err),
            standardOutput: out,
            standardError: err,
            combined: RepairText.joined(stdout: out, stderr: err)
        )
    }
}

private enum RepairText {
    static func decode(_ data: Data) -> String {
        String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
    }

    static func joined(stdout: String, stderr: String) -> String {
        if stderr.isEmpty { return stdout }
        if stdout.isEmpty { return stderr }
        return stdout + "\n" + stderr
    }

    static func fraction(tool: RepairExecutableKind, stdout: String, stderr: String) -> Double? {
        switch tool {
        case .mkclean:
            return MKCleanParser.parse(stdout: stdout, stderr: stderr, exitCode: 0).progress
        case .mkvmerge:
            return MKVMergeParser.parseRunOutput(stdout: stdout, stderr: stderr, exitCode: 0).progress
        case .mkvalidator:
            return nil
        }
    }
}

private final class RepairResumeBox: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<RepairProcessResult, Error>?

    init(_ continuation: CheckedContinuation<RepairProcessResult, Error>) {
        self.continuation = continuation
    }

    func resume(_ result: Result<RepairProcessResult, Error>) {
        lock.lock()
        let continuation = self.continuation
        self.continuation = nil
        lock.unlock()
        continuation?.resume(with: result)
    }
}
