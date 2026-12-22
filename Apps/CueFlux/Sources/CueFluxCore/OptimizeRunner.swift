import Foundation
import MediaCore
#if os(Linux)
import Glibc
#endif

public enum ReplaceKind: String, Equatable, Sendable {
    case originals = "Originals"
    case trash = "Trash"
    case trashFellBackToOriginals = "Trash→Originals fallback"
    case replaced = "Replace"
    case anotherFolder = "Another folder"
}

public struct OptimizeEnvironment: Sendable {
    public var freeBytes: @Sendable (URL) -> Int64?
    public var hasTrash: @Sendable (URL) -> Bool
    public var trash: @Sendable (URL) throws -> URL
    public var volumeName: @Sendable (URL) -> String
    public var now: @Sendable () -> Date
    /// Swaps the optimized temp over the original. The first URL is the original; the second is the temp.
    public var replaceItem: @Sendable (URL, URL) throws -> Void
    /// Hard-links the non-ASCII source to its ASCII alias. Tests can force this to fail.
    public var linkItem: @Sendable (URL, URL) throws -> Void
    /// Used when the hard link fails (exFAT, FAT32, some SMB shares).
    public var copyItem: @Sendable (URL, URL) throws -> Void

    public init(
        freeBytes: @escaping @Sendable (URL) -> Int64?,
        hasTrash: @escaping @Sendable (URL) -> Bool,
        trash: @escaping @Sendable (URL) throws -> URL,
        volumeName: @escaping @Sendable (URL) -> String,
        now: @escaping @Sendable () -> Date = { Date() },
        replaceItem: @escaping @Sendable (URL, URL) throws -> Void = { original, temp in
            try FileReplacer.swapInPlace(original: original, with: temp)
        },
        linkItem: @escaping @Sendable (URL, URL) throws -> Void = { source, destination in
            try CueFluxWorkFiles.linkItem(at: source, to: destination)
        },
        copyItem: @escaping @Sendable (URL, URL) throws -> Void = { source, destination in
            try CueFluxWorkFiles.copyItem(at: source, to: destination)
        }
    ) {
        self.freeBytes = freeBytes
        self.hasTrash = hasTrash
        self.trash = trash
        self.volumeName = volumeName
        self.now = now
        self.replaceItem = replaceItem
        self.linkItem = linkItem
        self.copyItem = copyItem
    }
}

public final class OptimizeStop: @unchecked Sendable {
    private let lock = NSLock()
    private var stop = false

    public init() {}

    public func requestStop() {
        lock.lock()
        stop = true
        lock.unlock()
    }

    /// Stop the file that is running now. Finish-first uses `requestStop()` and lets that file replace.
    public func requestAbort() {
        lock.lock()
        stop = true
        abort = true
        lock.unlock()
    }

    public func isRequested() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return stop
    }

    public func isAborting() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return abort
    }

    public func reset() {
        lock.lock()
        stop = false
        abort = false
        lock.unlock()
    }

    private var abort = false
}

public struct OptimizeLogLine: Equatable, Sendable {
    public var name: String
    public var strategy: String
    public var result: String
    public var bytes: Int64
    public var seconds: Double

    public init(name: String, strategy: String, result: String, bytes: Int64, seconds: Double) {
        self.name = name
        self.strategy = strategy
        self.result = result
        self.bytes = bytes
        self.seconds = seconds
    }

    public var message: String {
        let shown = String(format: "%.1f", seconds)
        return "Optimize \(name) \(strategy) \(result) \(bytes) bytes \(shown)s"
    }
}

public enum OptimizeEvent: Equatable, Sendable {
    case update(path: String, activity: OptimizeActivity)
    case log(OptimizeLogLine)
    case stopped(optimized: Int, total: Int)
    case finished(optimized: Int, failed: Int, total: Int, movedToTrash: Bool, usedOriginals: Bool)
}

public struct OptimizeRunner: Sendable {
    public var mkclean: any MkcleanRunning
    public var gate: VolumeReadGate
    public var inspector: CuesInspector
    public var environment: OptimizeEnvironment
    public var stop: OptimizeStop
    public var cleanup: OptimizeRunCleanup

    public init(
        mkclean: any MkcleanRunning,
        gate: VolumeReadGate = VolumeReadGate(),
        inspector: CuesInspector = CuesInspector(),
        environment: OptimizeEnvironment,
        stop: OptimizeStop = OptimizeStop(),
        cleanup: OptimizeRunCleanup = OptimizeRunCleanup()
    ) {
        self.mkclean = mkclean
        self.gate = gate
        self.inspector = inspector
        self.environment = environment
        self.stop = stop
        self.cleanup = cleanup
    }

    public func run(
        files: [ScannedFile],
        originals: OriginalsMode,
        destination: ChosenFolderTarget? = nil
    ) -> AsyncStream<OptimizeEvent> {
        let mkclean = self.mkclean
        let gate = self.gate
        let inspector = self.inspector
        let environment = self.environment
        let stop = self.stop
        let cleanup = self.cleanup
        let jobs = files.filter(\.isOptimizable)
        return AsyncStream { continuation in
            let task = Task {
                var optimized = 0
                var failed = 0
                var movedToTrash = false
                var usedOriginals = false
                for job in jobs {
                    continuation.yield(.update(path: job.url.path, activity: .waiting))
                }
                for job in jobs {
                    if Task.isCancelled || stop.isRequested() {
                        continuation.yield(.stopped(optimized: optimized, total: jobs.count))
                        continuation.finish()
                        return
                    }
                    continuation.yield(.update(path: job.url.path, activity: .optimizing(nil)))
                    let started = environment.now()
                    let outcome = await Self.process(
                        file: job,
                        originals: originals,
                        destination: destination,
                        mkclean: mkclean,
                        gate: gate,
                        inspector: inspector,
                        environment: environment,
                        stop: stop,
                        cleanup: cleanup,
                        reportProgress: { progress in
                            continuation.yield(.update(path: job.url.path, activity: .optimizing(progress)))
                        },
                        reportVerifying: {
                            continuation.yield(.update(path: job.url.path, activity: .verifying))
                        }
                    )
                    let seconds = environment.now().timeIntervalSince(started)
                    switch outcome {
                    case let .optimized(kind):
                        optimized += 1
                        switch kind {
                        case .trash:
                            movedToTrash = true
                        case .originals, .trashFellBackToOriginals, .anotherFolder:
                            usedOriginals = true
                        case .replaced:
                            break
                        }
                        continuation.yield(.update(path: job.url.path, activity: .optimized))
                        let line = OptimizeLogLine(
                            name: job.name,
                            strategy: kind.rawValue,
                            result: "Optimized",
                            bytes: job.size,
                            seconds: seconds
                        )
                        DebugLog.shared.record(.mkv, line.message)
                        continuation.yield(.log(line))
                    case let .failed(failure, strategy):
                        failed += 1
                        continuation.yield(.update(path: job.url.path, activity: .failed(failure)))
                        let line = OptimizeLogLine(
                            name: job.name,
                            strategy: strategy,
                            result: "Failed",
                            bytes: job.size,
                            seconds: seconds
                        )
                        DebugLog.shared.record(.mkv, line.message)
                        continuation.yield(.log(line))
                    case .cancelled:
                        let line = OptimizeLogLine(
                            name: job.name,
                            strategy: Self.intendedStrategy(originals: originals, hasTrash: environment.hasTrash(job.url)),
                            result: "Cancelled",
                            bytes: job.size,
                            seconds: seconds
                        )
                        DebugLog.shared.record(.mkv, line.message)
                        continuation.yield(.log(line))
                        continuation.yield(.stopped(optimized: optimized, total: jobs.count))
                        continuation.finish()
                        return
                    }
                    if stop.isRequested() {
                        continuation.yield(.stopped(optimized: optimized, total: jobs.count))
                        continuation.finish()
                        return
                    }
                }
                continuation.yield(
                    .finished(
                        optimized: optimized,
                        failed: failed,
                        total: jobs.count,
                        movedToTrash: movedToTrash,
                        usedOriginals: usedOriginals
                    )
                )
                continuation.finish()
            }
            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }

    private enum StepOutcome: Sendable {
        case optimized(ReplaceKind)
        case failed(OptimizeFailure, String)
        case cancelled
    }

    private static func process(
        file: ScannedFile,
        originals: OriginalsMode,
        destination: ChosenFolderTarget?,
        mkclean: any MkcleanRunning,
        gate: VolumeReadGate,
        inspector: CuesInspector,
        environment: OptimizeEnvironment,
        stop: OptimizeStop,
        cleanup: OptimizeRunCleanup,
        reportProgress: @escaping @Sendable (OptimizeProgress) -> Void,
        reportVerifying: @escaping @Sendable () -> Void
    ) async -> StepOutcome {
        let strategy = intendedStrategy(originals: originals, hasTrash: environment.hasTrash(file.url))
        let volumeKind = await gate.decision(for: file.url.path).kind
        do {
            let kind = try await gate.withPermit(for: file.url.path) {
                try await runFile(
                    file: file,
                    originals: originals,
                    destination: destination,
                    mkclean: mkclean,
                    inspector: inspector,
                    environment: environment,
                    stop: stop,
                    volumeKind: volumeKind,
                    cleanup: cleanup,
                    reportProgress: reportProgress,
                    reportVerifying: reportVerifying
                )
            }
            return .optimized(kind)
        } catch is CancellationError {
            return .cancelled
        } catch let failure as OptimizeFailure {
            return .failed(failure, strategy)
        } catch {
            if !FileManager.default.fileExists(atPath: file.url.path) {
                return .failed(.shareDropped(volume: environment.volumeName(file.url)), strategy)
            }
            return .failed(.mkclean(code: -1), strategy)
        }
    }

    private static func runFile(
        file: ScannedFile,
        originals: OriginalsMode,
        destination: ChosenFolderTarget?,
        mkclean: any MkcleanRunning,
        inspector: CuesInspector,
        environment: OptimizeEnvironment,
        stop: OptimizeStop,
        volumeKind: VolumeKind,
        cleanup: OptimizeRunCleanup,
        reportProgress: @escaping @Sendable (OptimizeProgress) -> Void,
        reportVerifying: @escaping @Sendable () -> Void
    ) async throws -> ReplaceKind {
        if stop.isAborting() { throw CancellationError() }
        let temp = CueFluxWorkFiles.tempURL(beside: file.url)
        if FileManager.default.fileExists(atPath: temp.path) {
            try? FileManager.default.removeItem(at: temp)
        }
        guard FileManager.default.fileExists(atPath: file.url.path) else {
            throw OptimizeFailure.shareDropped(volume: environment.volumeName(file.url))
        }
        if originals == .chosenFolder {
            try validateChosenFolder(file: file, destination: destination, environment: environment)
        }
        let needed = OptimizeSpace.bytesNeeded(largestFile: file.size)
        if let free = environment.freeBytes(file.url), free < needed {
            throw OptimizeFailure.diskFull(volume: environment.volumeName(file.url))
        }
        var alias: URL?
        cleanup.track(alias: nil, temp: temp)
        defer {
            if let alias {
                try? FileManager.default.removeItem(at: alias)
            }
            try? FileManager.default.removeItem(at: temp)
            cleanup.untrack()
        }
        if CueFluxWorkFiles.needsInputAlias(file.url.lastPathComponent) {
            alias = try makeInputAlias(for: file, environment: environment, outputNeeded: needed)
            cleanup.track(alias: alias, temp: temp)
        }
        let source = alias ?? file.url
        let before = try? FileManager.default.attributesOfItem(atPath: file.url.path)
        let sizeBefore = (before?[.size] as? NSNumber)?.int64Value
        let modifiedBefore = before?[.modificationDate] as? Date

        let clock = OptimizePassClock(name: file.name, kind: volumeKind, started: environment.now())
        let result: MkcleanRunResult
        do {
            defer {
                DebugLog.shared.record(.mkv, clock.fileLine(at: environment.now()))
            }
            result = try await mkclean.run(input: source, output: temp) { progress in
                reportProgress(progress)
                for line in clock.note(progress, now: environment.now()) {
                    DebugLog.shared.record(.mkv, line)
                }
            }
        } catch is CancellationError {
            throw CancellationError()
        } catch is MkcleanStalled {
            throw OptimizeFailure.timedOut()
        } catch {
            if !FileManager.default.fileExists(atPath: file.url.path) {
                throw OptimizeFailure.shareDropped(volume: environment.volumeName(file.url))
            }
            throw OptimizeFailure.mkclean(code: -1)
        }
        try Task.checkCancellation()
        if stop.isAborting() { throw CancellationError() }
        guard result.status == 0 else {
            throw OptimizeFailure.mkclean(code: result.status)
        }
        guard MkcleanInvocation.containsForbiddenFlag(result.arguments) == false else {
            throw OptimizeFailure.mkclean(code: -1)
        }
        let after = try? FileManager.default.attributesOfItem(atPath: file.url.path)
        let sizeAfter = (after?[.size] as? NSNumber)?.int64Value
        let modifiedAfter = after?[.modificationDate] as? Date
        if sizeBefore != sizeAfter || modifiedBefore != modifiedAfter {
            throw OptimizeFailure.fileChanged()
        }
        reportVerifying()
        let inspection = inspector.inspectQuiet(url: temp)
        guard case .front = inspection.status else {
            throw OptimizeFailure.verify("Cues not at front")
        }
        let originalSummary: MatroskaSummary
        let candidateSummary: MatroskaSummary
        do {
            originalSummary = try MatroskaSummaryReader.read(url: file.url, source: inspector.source)
            candidateSummary = try MatroskaSummaryReader.read(url: temp, source: inspector.source)
        } catch {
            throw OptimizeFailure.verify("track count differs")
        }
        if let reason = MatroskaSummaryReader.difference(originalSummary, candidateSummary) {
            throw OptimizeFailure.verify(reason)
        }
        try Task.checkCancellation()
        if stop.isAborting() { throw CancellationError() }
        if originals == .chosenFolder {
            return try moveOriginalToChosenFolder(
                file: file,
                temp: temp,
                destination: destination,
                environment: environment
            )
        }
        do {
            return try FileReplacer.replace(
                original: file.url,
                temp: temp,
                originals: originals,
                hasTrash: environment.hasTrash(file.url),
                trash: environment.trash,
                replaceItem: environment.replaceItem
            )
        } catch let error as VolumeTrashError {
            let destination = originals == .trash ? "the Trash" : "Originals"
            switch error {
            case .noTrash:
                return try FileReplacer.replace(
                    original: file.url,
                    temp: temp,
                    originals: .folder,
                    hasTrash: false,
                    trash: environment.trash,
                    replaceItem: environment.replaceItem
                )
            case let .failed(reason):
                throw OptimizeFailure.couldNotMove(destination: destination, reason: reason)
            }
        } catch let error as ReplaceFailure {
            let destination = originals == .trash ? "the Trash" : "Originals"
            throw OptimizeFailure.couldNotMove(destination: destination, reason: error.reason)
        }
    }

    /// ASCII file names are passed through. A non-ASCII name becomes a same-folder hard link, or a copy if linking fails.
    private static func makeInputAlias(
        for file: ScannedFile,
        environment: OptimizeEnvironment,
        outputNeeded: Int64
    ) throws -> URL {
        let folder = file.url.deletingLastPathComponent()
        let alias = folder.appendingPathComponent(CueFluxWorkFiles.inputAliasName())
        do {
            try environment.linkItem(file.url, alias)
            return alias
        } catch {
            try? FileManager.default.removeItem(at: alias)
            let extra = max(Int64(0), file.size)
            let (sum, overflow) = outputNeeded.addingReportingOverflow(extra)
            let copyNeeded = overflow ? Int64.max : sum
            if let free = environment.freeBytes(file.url), free < copyNeeded {
                throw OptimizeFailure.diskFull(volume: environment.volumeName(file.url))
            }
            do {
                try environment.copyItem(file.url, alias)
            } catch {
                try? FileManager.default.removeItem(at: alias)
                throw error
            }
            return alias
        }
    }

    static func intendedStrategy(originals: OriginalsMode, hasTrash: Bool) -> String {
        switch originals {
        case .replace:
            return ReplaceKind.replaced.rawValue
        case .trash where hasTrash:
            return ReplaceKind.trash.rawValue
        case .trash:
            return ReplaceKind.trashFellBackToOriginals.rawValue
        case .folder:
            return ReplaceKind.originals.rawValue
        case .chosenFolder:
            return ReplaceKind.anotherFolder.rawValue
        }
    }

    /// Fails before mkclean when another-folder originals cannot run for this file.
    private static func validateChosenFolder(
        file: ScannedFile,
        destination: ChosenFolderTarget?,
        environment: OptimizeEnvironment
    ) throws {
        guard let destination else {
            throw OptimizeFailure.anotherFolderMoveFailed(
                displayName: "another folder",
                reason: "No folder is chosen for originals."
            )
        }
        let chosenFolder = destination.chosenFolder
        let displayName = ChosenFolderMove.displayName(of: chosenFolder)
        var isDirectory = ObjCBool(false)
        let exists = FileManager.default.fileExists(atPath: chosenFolder.path, isDirectory: &isDirectory)
        if !exists || !isDirectory.boolValue {
            throw OptimizeFailure.anotherFolderUnavailable(displayName: displayName)
        }
        let volumeName = environment.volumeName(destination.scannedRoot)
        guard destination.destination(for: file.url, volumeName: volumeName) != nil else {
            throw OptimizeFailure.anotherFolderMoveFailed(
                displayName: displayName,
                reason: "The file is not inside the scanned folder."
            )
        }
        if !ChosenFolderMove.sameVolume(file.url, chosenFolder),
           let free = environment.freeBytes(chosenFolder),
           free < file.size {
            throw OptimizeFailure.diskFull(volume: environment.volumeName(chosenFolder))
        }
    }

    /// Puts the original under the chosen folder and the optimized temp in its place.
    private static func moveOriginalToChosenFolder(
        file: ScannedFile,
        temp: URL,
        destination: ChosenFolderTarget?,
        environment: OptimizeEnvironment
    ) throws -> ReplaceKind {
        guard let destination else {
            throw OptimizeFailure.anotherFolderMoveFailed(
                displayName: "another folder",
                reason: "No folder is chosen for originals."
            )
        }
        let displayName = ChosenFolderMove.displayName(of: destination.chosenFolder)
        let volumeName = environment.volumeName(destination.scannedRoot)
        guard let placed = destination.destination(for: file.url, volumeName: volumeName) else {
            throw OptimizeFailure.anotherFolderMoveFailed(
                displayName: displayName,
                reason: "The file is not inside the scanned folder."
            )
        }
        guard let relativeDirectory = ChosenFolderMove.relativeComponents(
            from: destination.chosenFolder,
            to: placed.deletingLastPathComponent()
        ) else {
            throw OptimizeFailure.anotherFolderMoveFailed(
                displayName: displayName,
                reason: "The destination path left the chosen folder."
            )
        }
        do {
            try ChosenFolderMove.perform(
                original: file.url,
                temp: temp,
                chosenFolder: destination.chosenFolder,
                relativeDirectory: relativeDirectory,
                fileName: file.url.lastPathComponent,
                displayName: displayName,
                sameVolume: ChosenFolderMove.sameVolume,
                copyItem: { source, target in
                    try FileManager.default.copyItem(at: source, to: target)
                },
                moveItem: { source, target in
                    try FileManager.default.moveItem(at: source, to: target)
                },
                replaceItem: environment.replaceItem,
                owner: destination.ownerPath
            )
        } catch let error as ChosenFolderMoveError {
            switch error {
            case let .destinationMissing(name):
                throw OptimizeFailure.anotherFolderUnavailable(displayName: name)
            case let .failed(name, reason):
                throw OptimizeFailure.anotherFolderMoveFailed(displayName: name, reason: reason)
            }
        } catch {
            throw OptimizeFailure.anotherFolderMoveFailed(
                displayName: displayName,
                reason: error.localizedDescription
            )
        }
        return .anotherFolder
    }
}

/// One debug line when a mkclean pass finishes, plus a total line for the file.
public enum OptimizePassLog {
    public static func pass(pass: Int, passCount: Int, name: String, kind: VolumeKind, seconds: Double) -> String {
        "Optimize pass \(pass) of \(passCount) \(name) \(kind.rawValue) \(shown(seconds))s"
    }

    public static func file(name: String, kind: VolumeKind, seconds: Double) -> String {
        "Optimize file \(name) \(kind.rawValue) \(shown(seconds))s"
    }

    private static func shown(_ seconds: Double) -> String {
        String(format: "%.1f", seconds)
    }
}

/// Times each mkclean pass. A pass closes at 100%, or when the next pass starts.
public final class OptimizePassClock: @unchecked Sendable {
    public let name: String
    public let kind: VolumeKind
    private let lock = NSLock()
    private let fileStarted: Date
    private var passStarted: Date
    private var currentPass: Int?
    private var passCount: Int
    private var logged: Set<Int>

    public init(name: String, kind: VolumeKind, started: Date) {
        self.name = name
        self.kind = kind
        self.fileStarted = started
        self.passStarted = started
        self.passCount = 1
        self.logged = []
    }

    public func note(_ progress: OptimizeProgress, now: Date) -> [String] {
        lock.lock()
        defer { lock.unlock() }
        var lines: [String] = []
        if let current = currentPass, current != progress.pass {
            if !logged.contains(current) {
                lines.append(
                    OptimizePassLog.pass(
                        pass: current,
                        passCount: passCount,
                        name: name,
                        kind: kind,
                        seconds: now.timeIntervalSince(passStarted)
                    )
                )
                logged.insert(current)
            }
            passStarted = now
        }
        currentPass = progress.pass
        passCount = progress.passCount
        if progress.percent >= 100, !logged.contains(progress.pass) {
            lines.append(
                OptimizePassLog.pass(
                    pass: progress.pass,
                    passCount: progress.passCount,
                    name: name,
                    kind: kind,
                    seconds: now.timeIntervalSince(passStarted)
                )
            )
            logged.insert(progress.pass)
        }
        return lines
    }

    public func fileLine(at now: Date) -> String {
        OptimizePassLog.file(name: name, kind: kind, seconds: now.timeIntervalSince(fileStarted))
    }
}

public struct ReplaceFailure: Error, Equatable {
    public var reason: String

    public init(reason: String) {
        self.reason = reason
    }
}

public enum FileReplacer {
    /// Atomically puts the temp in the original's place. Same folder, so a rename replaces the file.
    /// Public so the default `replaceItem` closure can call it. Default arguments may only reference public symbols.
    public static func swapInPlace(original: URL, with temp: URL) throws {
        #if os(macOS)
        _ = try FileManager.default.replaceItemAt(original, withItemAt: temp)
        #else
        try PosixReplace.rename(from: temp, to: original)
        #endif
    }

    public static func replace(
        original: URL,
        temp: URL,
        originals: OriginalsMode,
        hasTrash: Bool,
        trash: @Sendable (URL) throws -> URL,
        replaceItem: @Sendable (URL, URL) throws -> Void
    ) throws -> ReplaceKind {
        if originals == .replace {
            do {
                try replaceItem(original, temp)
            } catch let error as ReplaceFailure {
                try? FileManager.default.removeItem(at: temp)
                throw OptimizeFailure.couldNotReplace(reason: error.reason)
            } catch {
                try? FileManager.default.removeItem(at: temp)
                throw OptimizeFailure.couldNotReplace(reason: error.localizedDescription)
            }
            return .replaced
        }
        let preferTrash = originals == .trash
        if preferTrash && hasTrash {
            let parked: URL
            do {
                parked = try trash(original)
            } catch let error as VolumeTrashError {
                if case .noTrash = error {
                    _ = try moveToOriginals(original: original, temp: temp)
                    return .trashFellBackToOriginals
                }
                throw error
            }
            do {
                try FileManager.default.moveItem(at: temp, to: original)
            } catch {
                if !FileManager.default.fileExists(atPath: original.path) {
                    try? FileManager.default.moveItem(at: parked, to: original)
                }
                try? FileManager.default.removeItem(at: temp)
                throw ReplaceFailure(reason: error.localizedDescription)
            }
            return .trash
        }
        if preferTrash {
            _ = try moveToOriginals(original: original, temp: temp)
            return .trashFellBackToOriginals
        }
        _ = try moveToOriginals(original: original, temp: temp)
        return .originals
    }

    public static func originalsDestination(folder: URL, name: String, exists: (String) -> Bool) -> URL {
        let ext = (name as NSString).pathExtension
        let base = (name as NSString).deletingPathExtension
        var candidate = folder.appendingPathComponent(name)
        var number = 2
        while exists(candidate.path) {
            let next = ext.isEmpty ? "\(base) (\(number))" : "\(base) (\(number)).\(ext)"
            candidate = folder.appendingPathComponent(next)
            number += 1
        }
        return candidate
    }

    private static func moveToOriginals(original: URL, temp: URL) throws -> URL {
        let folder = original.deletingLastPathComponent().appendingPathComponent("Originals", isDirectory: true)
        if !FileManager.default.fileExists(atPath: folder.path) {
            do {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            } catch {
                try? FileManager.default.removeItem(at: temp)
                throw ReplaceFailure(reason: error.localizedDescription)
            }
        }
        let parked = originalsDestination(folder: folder, name: original.lastPathComponent) { path in
            FileManager.default.fileExists(atPath: path)
        }
        do {
            try FileManager.default.moveItem(at: original, to: parked)
        } catch {
            try? FileManager.default.removeItem(at: temp)
            throw ReplaceFailure(reason: error.localizedDescription)
        }
        do {
            try FileManager.default.moveItem(at: temp, to: original)
        } catch {
            if !FileManager.default.fileExists(atPath: original.path) {
                try? FileManager.default.moveItem(at: parked, to: original)
            }
            try? FileManager.default.removeItem(at: temp)
            throw ReplaceFailure(reason: error.localizedDescription)
        }
        return parked
    }
}

#if os(Linux)
private enum PosixReplace {
    static func rename(from source: URL, to destination: URL) throws {
        try source.withUnsafeFileSystemRepresentation { sourcePath in
            guard let sourcePath else {
                throw ReplaceFailure(reason: "The file path could not be read.")
            }
            try destination.withUnsafeFileSystemRepresentation { destinationPath in
                guard let destinationPath else {
                    throw ReplaceFailure(reason: "The file path could not be read.")
                }
                if Glibc.rename(sourcePath, destinationPath) != 0 {
                    throw ReplaceFailure(reason: String(cString: strerror(errno)))
                }
            }
        }
    }
}
#endif
