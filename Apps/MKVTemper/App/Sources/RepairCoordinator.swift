import Foundation
import MediaCore
import MKVTemperCore
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

/// One file the fix queue hands to the repair executor.
struct RepairRequest: Equatable {
    var id: UUID
    var sourceURL: URL
    var initialRoute: RepairRoute
    var outputMode: OutputMode
    var scanRoots: [String]
    var sourceFileSize: Int64

    init(
        id: UUID,
        sourceURL: URL,
        initialRoute: RepairRoute,
        outputMode: OutputMode,
        scanRoots: [String],
        sourceFileSize: Int64
    ) {
        self.id = id
        self.sourceURL = sourceURL
        self.initialRoute = initialRoute
        self.outputMode = outputMode
        self.scanRoots = scanRoots
        self.sourceFileSize = sourceFileSize
    }
}

/// Row state for one file. `id` is the scan-row UUID.
struct RepairRowUpdate: Equatable {
    var id: UUID
    var status: FixRowStatus
    var verificationText: String
    var outputPath: String?
    var rawLog: String
    var remainingErrorCodes: [String]
    var remainingWarningCodes: [String]
    var step: Int
    var total: Int
    var percent: Int

    init(
        id: UUID,
        status: FixRowStatus,
        verificationText: String,
        outputPath: String? = nil,
        rawLog: String = "",
        remainingErrorCodes: [String] = [],
        remainingWarningCodes: [String] = [],
        step: Int = 1,
        total: Int = 1,
        percent: Int = 0
    ) {
        self.id = id
        self.status = status
        self.verificationText = verificationText
        self.outputPath = outputPath
        self.rawLog = rawLog
        self.remainingErrorCodes = remainingErrorCodes
        self.remainingWarningCodes = remainingWarningCodes
        self.step = step
        self.total = total
        self.percent = percent
    }
}

/// Repairs one file at a time. Tool output is coalesced to about 10 Hz.
/// Terminal row states are delivered immediately.
@MainActor
final class RepairCoordinator {
    private var runner: RepairProcessRunning
    private let makeRunner: (() -> RepairProcessRunning)?
    private let executablePath: (RepairExecutableKind) -> String?
    private let now: @Sendable () -> Date
    private var updateHandler: ((RepairRowUpdate) -> Void)?
    private var cancelled = false
    private var acceptingProgress = false
    private var committedLog = ""

    /// `runner` nil builds a fresh `RepairRunner` for each `repair(_:onUpdate:)` call.
    /// Cancel latches that runner, so the next batch must not reuse it.
    init(
        runner: RepairProcessRunning? = nil,
        executablePath: @escaping (RepairExecutableKind) -> String? = RepairCoordinator.bundledToolPath,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        if let runner {
            self.runner = runner
            self.makeRunner = nil
        } else {
            self.runner = RepairRunner()
            self.makeRunner = { RepairRunner() }
        }
        self.executablePath = executablePath
        self.now = now
    }

    /// SIGTERM, then SIGKILL after two seconds, via `RepairRunner`. Stops the queue.
    func cancel() {
        cancelled = true
        acceptingProgress = false
        runner.cancel()
    }

    func repair(
        _ requests: [RepairRequest],
        onUpdate: @escaping (RepairRowUpdate) -> Void
    ) async {
        if let makeRunner {
            runner = makeRunner()
        }
        cancelled = false
        updateHandler = onUpdate
        defer {
            updateHandler = nil
            acceptingProgress = false
        }
        for request in requests {
            if stopRequested {
                publishCancelled(request.id)
                continue
            }
            await repairOne(request)
        }
    }

    static func bundledToolPath(_ kind: RepairExecutableKind) -> String? {
        switch kind {
        case .mkclean:
            return ToolPaths.mkclean()?.path
        case .mkvmerge:
            return ToolPaths.mkvmerge()?.path
        case .mkvalidator:
            return ToolPaths.mkvalidator()?.path
        }
    }

    private var stopRequested: Bool {
        cancelled || Task.isCancelled
    }

    private func repairOne(_ request: RepairRequest) async {
        acceptingProgress = false
        committedLog = ""

        switch request.initialRoute {
        case .manual:
            publishUnresolved(request.id, reason: "Manual review")
            return
        case .ignore:
            publishUnresolved(request.id, reason: "Ignored")
            return
        case .mkclean, .mkvmergeThenMkclean:
            break
        }

        let sourcePath = request.sourceURL.path
        let destination: OutputDestination
        do {
            destination = try OutputLayout.resolve(
                sourcePath: sourcePath,
                mode: request.outputMode,
                scanRoots: request.scanRoots
            )
        } catch let error as OutputLayoutError {
            publishFailed(request.id, message: layoutMessage(error))
            return
        } catch {
            publishFailed(request.id, message: "Repair failed")
            return
        }

        if collision(at: destination.outputPath) {
            publishFailed(request.id, message: "Output already exists")
            return
        }

        switch RepairFreeSpace.decision(requiredBytes: request.sourceFileSize, directoryPath: destination.workDirectoryPath) {
        case .blockShortfall(let requiredBytes, let availableBytes):
            publishFailed(
                request.id,
                message: "Not enough free space (\(availableBytes) bytes available, \(requiredBytes) bytes required)"
            )
            return
        case .warnProceed:
            DebugLog.shared.record(
                .tool,
                "Free space could not be measured; continuing",
                isWarning: true
            )
        case .proceed:
            break
        }

        if stopRequested {
            publishCancelled(request.id)
            return
        }

        let workDirectory = destination.workDirectoryPath
        do {
            try FileManager.default.createDirectory(atPath: workDirectory, withIntermediateDirectories: true)
        } catch {
            publishFailed(request.id, message: "Could not create the output folder")
            return
        }
        RepairFileOps.sweepOwnedWorkFiles(at: workDirectory)

        let workSet = RepairWorkFiles.WorkSet(id: request.id.uuidString)
        // Every exit, including cancel and failure, removes only `.mkvtemper-*.mkv` names.
        defer { RepairFileOps.sweepOwnedWorkFiles(at: workDirectory) }

        let aliasPath = RepairFileOps.joined(workDirectory, workSet.inputAliasName)
        do {
            _ = try RepairFileOps.linkOrCopy(from: sourcePath, to: aliasPath)
        } catch {
            publishFailed(request.id, message: "Could not prepare the work file")
            return
        }

        if stopRequested {
            publishCancelled(request.id)
            return
        }

        await runRoute(
            request.initialRoute,
            fileID: request.id,
            workDirectory: workDirectory,
            workSet: workSet,
            destination: destination
        )
    }

    private func runRoute(
        _ initialRoute: RepairRoute,
        fileID: UUID,
        workDirectory: String,
        workSet: RepairWorkFiles.WorkSet,
        destination: OutputDestination
    ) async {
        var route = initialRoute
        var escalated = false
        let tempPath = RepairFileOps.joined(workDirectory, workSet.tempOutputName)

        while true {
            if stopRequested {
                publishCancelled(fileID, rawLog: committedLog)
                return
            }
            let plan = RepairPlan.plan(
                for: route,
                inputName: workSet.inputAliasName,
                intermediateName: workSet.intermediateName,
                outputName: workSet.tempOutputName
            )
            let steps = await runSteps(plan, fileID: fileID, workDirectory: workDirectory)
            if steps.cancelled || stopRequested {
                publishCancelled(fileID, rawLog: committedLog)
                return
            }
            if let failure = steps.failure {
                publishFailed(fileID, message: failure, rawLog: committedLog)
                return
            }

            let validation = await runValidator(
                fileName: workSet.tempOutputName,
                fileID: fileID,
                workDirectory: workDirectory,
                step: max(plan.steps.count, 1),
                total: max(plan.steps.count, 1)
            )
            if validation.cancelled || stopRequested {
                publishCancelled(fileID, rawLog: committedLog)
                return
            }
            if let failure = validation.failure {
                publishFailed(fileID, message: failure, rawLog: committedLog)
                return
            }

            let verifyResult = MKValidatorParser.parse(
                stdout: validation.standardOutput,
                stderr: validation.standardError,
                exitCode: validation.status
            )
            if !escalated
                && !stopRequested
                && RepairPlan.shouldEscalate(
                    from: route,
                    mkcleanExitCode: steps.mkcleanExitCode,
                    verifyResult: verifyResult
                )
            {
                RepairFileOps.removeIfOwned(at: tempPath)
                route = .mkvmergeThenMkclean
                escalated = true
                continue
            }

            commitOrUnresolved(
                verifyResult: verifyResult,
                exitCode: validation.status,
                fileID: fileID,
                destination: destination,
                tempPath: tempPath
            )
            return
        }
    }

    private func runSteps(
        _ plan: RepairPlan,
        fileID: UUID,
        workDirectory: String
    ) async -> StepOutcome {
        var mkcleanExitCode: Int32 = 0
        let total = plan.steps.count
        for (offset, step) in plan.steps.enumerated() {
            if stopRequested {
                return StepOutcome(mkcleanExitCode: mkcleanExitCode, cancelled: true, failure: nil)
            }
            let stepNumber = offset + 1
            let kind: RepairExecutableKind = step.tool == .mkvmerge ? .mkvmerge : .mkclean
            guard let executable = executablePath(kind) else {
                return StepOutcome(
                    mkcleanExitCode: mkcleanExitCode,
                    cancelled: false,
                    failure: "\(step.label) is not available"
                )
            }
            acceptingProgress = true
            publishProgress(
                fileID: fileID,
                status: .repairing,
                step: stepNumber,
                total: total,
                percent: 0,
                rawLog: committedLog
            )
            let completion = await runTool(
                executable: executable,
                arguments: step.arguments,
                workDirectory: workDirectory,
                kind: kind,
                fileID: fileID,
                step: stepNumber,
                total: total,
                toolName: step.label,
                publishProgress: true
            )
            committedLog = joinedLog(committedLog, completion.combined)
            if completion.cancelled || stopRequested {
                return StepOutcome(mkcleanExitCode: mkcleanExitCode, cancelled: true, failure: nil)
            }
            if let failure = completion.failure {
                return StepOutcome(mkcleanExitCode: mkcleanExitCode, cancelled: false, failure: failure)
            }
            if step.tool == .mkclean {
                mkcleanExitCode = completion.status
            }
        }
        return StepOutcome(mkcleanExitCode: mkcleanExitCode, cancelled: false, failure: nil)
    }

    private func runValidator(
        fileName: String,
        fileID: UUID,
        workDirectory: String,
        step: Int,
        total: Int
    ) async -> ToolCompletion {
        guard let executable = executablePath(.mkvalidator) else {
            return ToolCompletion(failure: "mkvalidator is not available")
        }
        acceptingProgress = true
        publishProgress(
            fileID: fileID,
            status: .revalidating,
            step: step,
            total: total,
            percent: 0,
            rawLog: committedLog
        )
        let completion = await runTool(
            executable: executable,
            arguments: RepairWorkFiles.validatorArguments(forFilename: fileName),
            workDirectory: workDirectory,
            kind: .mkvalidator,
            fileID: fileID,
            step: step,
            total: total,
            toolName: "mkvalidator",
            publishProgress: false
        )
        committedLog = joinedLog(committedLog, completion.combined)
        return completion
    }

    private func runTool(
        executable: String,
        arguments: [String],
        workDirectory: String,
        kind: RepairExecutableKind,
        fileID: UUID,
        step: Int,
        total: Int,
        toolName: String,
        publishProgress: Bool
    ) async -> ToolCompletion {
        let (stream, continuation) = AsyncStream.makeStream(of: ToolTick.self)
        let gate = RepairProgressGate(now: now) { fraction, combined in
            continuation.yield(ToolTick(fraction: fraction, combined: combined))
        }
        let consumer = Task { @MainActor in
            for await tick in stream {
                self.noteToolProgress(tick, fileID: fileID, step: step, total: total)
            }
        }
        let workDirectoryURL = URL(fileURLWithPath: workDirectory, isDirectory: true)
        let progress: @Sendable (RepairProcessProgress) -> Void = { update in
            if publishProgress {
                gate.receive(update)
            }
        }
        do {
            let result = try await runner.run(
                executable: executable,
                arguments: arguments,
                workDirectoryURL: workDirectoryURL,
                tool: kind,
                onProgress: progress
            )
            if result.cancelled || stopRequested {
                acceptingProgress = false
            }
            continuation.finish()
            await consumer.value
            if result.cancelled || stopRequested {
                return ToolCompletion(
                    status: result.status,
                    standardOutput: result.standardOutput,
                    standardError: result.standardError,
                    combined: result.combined,
                    cancelled: true,
                    failure: nil
                )
            }
            return ToolCompletion(
                status: result.status,
                standardOutput: result.standardOutput,
                standardError: result.standardError,
                combined: result.combined,
                cancelled: false,
                failure: nil
            )
        } catch {
            acceptingProgress = false
            continuation.finish()
            await consumer.value
            if stopRequested {
                return ToolCompletion(cancelled: true)
            }
            return ToolCompletion(failure: startFailureMessage(error, toolName: toolName))
        }
    }

    private func noteToolProgress(_ tick: ToolTick, fileID: UUID, step: Int, total: Int) {
        guard acceptingProgress, !stopRequested else { return }
        let percent = percent(from: tick.fraction)
        publishProgress(
            fileID: fileID,
            status: .repairing,
            step: step,
            total: total,
            percent: percent,
            rawLog: joinedLog(committedLog, tick.combined)
        )
    }

    private func commitOrUnresolved(
        verifyResult: MKValidatorResult,
        exitCode: Int32,
        fileID: UUID,
        destination: OutputDestination,
        tempPath: String
    ) {
        switch FixAcceptance.evaluate(verifyResult: verifyResult, exitCode: exitCode) {
        case .commit:
            if collision(at: destination.outputPath) {
                publishFailed(fileID, message: "Output already exists", rawLog: committedLog)
                return
            }
            do {
                try FileManager.default.moveItem(atPath: tempPath, toPath: destination.outputPath)
            } catch {
                let message = collision(at: destination.outputPath)
                    ? "Output already exists"
                    : "Could not write the repaired file"
                publishFailed(fileID, message: message, rawLog: committedLog)
                return
            }
            publishTerminal(
                RepairRowUpdate(
                    id: fileID,
                    status: .repaired,
                    verificationText: FixRowStatus.repaired.verificationText(),
                    outputPath: destination.outputPath,
                    rawLog: committedLog
                )
            )
        case .unresolved(let remainingErrorCodes, let remainingWarningCodes, let reason):
            publishUnresolved(
                fileID,
                reason: reason,
                remainingErrorCodes: remainingErrorCodes,
                remainingWarningCodes: remainingWarningCodes,
                rawLog: committedLog
            )
        }
    }

    private func collision(at path: String) -> Bool {
        do {
            try OutputLayout.checkCollision(destinationPath: path) { candidate in
                FileManager.default.fileExists(atPath: candidate)
            }
            return false
        } catch {
            return true
        }
    }

    private func publishProgress(
        fileID: UUID,
        status: FixRowStatus,
        step: Int,
        total: Int,
        percent: Int,
        rawLog: String
    ) {
        guard let updateHandler else { return }
        updateHandler(
            RepairRowUpdate(
                id: fileID,
                status: status,
                verificationText: status.verificationText(step: step, total: total, percent: percent),
                rawLog: rawLog,
                step: step,
                total: total,
                percent: percent
            )
        )
    }

    private func publishFailed(_ fileID: UUID, message: String, rawLog: String = "") {
        publishTerminal(
            RepairRowUpdate(
                id: fileID,
                status: .failed,
                verificationText: FixRowStatus.failed.verificationText(failureReason: message),
                rawLog: rawLog
            )
        )
    }

    private func publishUnresolved(
        _ fileID: UUID,
        reason: String,
        remainingErrorCodes: [String] = [],
        remainingWarningCodes: [String] = [],
        rawLog: String = ""
    ) {
        let text = reason.isEmpty ? "Unresolved" : reason
        publishTerminal(
            RepairRowUpdate(
                id: fileID,
                status: .unresolved,
                verificationText: text,
                rawLog: rawLog,
                remainingErrorCodes: remainingErrorCodes,
                remainingWarningCodes: remainingWarningCodes
            )
        )
    }

    private func publishCancelled(_ fileID: UUID, rawLog: String = "") {
        cancelled = true
        publishTerminal(
            RepairRowUpdate(
                id: fileID,
                status: .cancelled,
                verificationText: FixRowStatus.cancelled.verificationText(),
                rawLog: rawLog
            )
        )
    }

    /// Terminal states skip the progress throttle.
    private func publishTerminal(_ update: RepairRowUpdate) {
        acceptingProgress = false
        updateHandler?(update)
    }

    private func layoutMessage(_ error: OutputLayoutError) -> String {
        switch error {
        case .destinationEqualsSource:
            return "Destination equals the source"
        case .missingOutputFolder:
            return "Missing output folder"
        case .outputAlreadyExists:
            return "Output already exists"
        }
    }

    private func startFailureMessage(_ error: Error, toolName: String) -> String {
        if let failure = error as? ToolFailure, let description = failure.errorDescription {
            return description
        }
        return "\(toolName) could not start"
    }

    private func percent(from fraction: Double) -> Int {
        let scaled = Int((fraction * 100).rounded())
        if scaled < 0 { return 0 }
        if scaled > 100 { return 100 }
        return scaled
    }

    private func joinedLog(_ base: String, _ addition: String) -> String {
        if addition.isEmpty { return base }
        if base.isEmpty { return addition }
        if base.hasSuffix("\n") { return base + addition }
        return base + "\n" + addition
    }
}

private struct StepOutcome {
    var mkcleanExitCode: Int32
    var cancelled: Bool
    var failure: String?
}

private struct ToolCompletion {
    var status: Int32 = -1
    var standardOutput: String = ""
    var standardError: String = ""
    var combined: String = ""
    var cancelled: Bool = false
    var failure: String?
}

private struct ToolTick: Sendable {
    var fraction: Double
    var combined: String
}

/// Drops tool ticks that arrive faster than `ProgressThrottle` allows.
private final class RepairProgressGate: @unchecked Sendable {
    private let lock = NSLock()
    private var throttle = ProgressThrottle(minimumInterval: ProgressThrottle.defaultInterval)
    private let now: @Sendable () -> Date
    private let yield: @Sendable (Double, String) -> Void

    init(now: @escaping @Sendable () -> Date, yield: @escaping @Sendable (Double, String) -> Void) {
        self.now = now
        self.yield = yield
    }

    func receive(_ progress: RepairProcessProgress) {
        guard let fraction = progress.progress else { return }
        let combined = progress.combined
        let moment = now()
        lock.lock()
        let allow = throttle.shouldPublish(at: moment)
        lock.unlock()
        guard allow else { return }
        yield(fraction, combined)
    }
}

/// Volume capacity for the destination. Resource keys win; `statfs` fills gaps.
private enum RepairFreeSpace {
    static func decision(requiredBytes: Int64, directoryPath: String) -> FreeSpaceDecision {
        VolumeFreeSpace.evaluate(
            requiredBytes: requiredBytes,
            availableBytes: availableBytes(forPath: directoryPath)
        )
    }

    static func availableBytes(forPath path: String) -> Int64? {
        let probe = existingPath(path)
        let url = URL(fileURLWithPath: probe, isDirectory: true)
        let values = try? url.resourceValues(forKeys: [
            .volumeAvailableCapacityForImportantUsageKey,
            .volumeAvailableCapacityKey,
        ])
        let important = values?.volumeAvailableCapacityForImportantUsage
        let available = values?.volumeAvailableCapacity.map { Int64($0) }
        let fallback = statfsAvailableBytes(at: probe)
        return VolumeFreeSpace.choose(important: important, available: available, statfs: fallback)
    }

    private static func existingPath(_ path: String) -> String {
        var current = path
        let manager = FileManager.default
        while current != "/", current != ".", !current.isEmpty, !manager.fileExists(atPath: current) {
            let parent = parentPath(current)
            if parent == current { break }
            current = parent
        }
        return current.isEmpty ? "/" : current
    }

    private static func parentPath(_ path: String) -> String {
        if path == "/" { return "/" }
        guard let slash = path.lastIndex(of: "/") else { return "." }
        if slash == path.startIndex { return "/" }
        return String(path[..<slash])
    }

    private static func statfsAvailableBytes(at path: String) -> Int64? {
        var stats = statfs()
        let result = path.withCString { pointer in
            statfs(pointer, &stats)
        }
        guard result == 0 else { return nil }
        return product(blockSize: stats.f_bsize, blocks: stats.f_bavail)
    }

    private static func product(blockSize: some BinaryInteger, blocks: some BinaryInteger) -> Int64? {
        guard let size = Int64(exactly: blockSize), let count = Int64(exactly: blocks) else { return nil }
        if size < 0 || count < 0 { return nil }
        let (value, overflow) = size.multipliedReportingOverflow(by: count)
        return overflow ? nil : value
    }
}
