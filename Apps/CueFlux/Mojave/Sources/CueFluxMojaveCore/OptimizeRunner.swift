import Foundation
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

    public init(
        freeBytes: @escaping @Sendable (URL) -> Int64?,
        hasTrash: @escaping @Sendable (URL) -> Bool,
        trash: @escaping @Sendable (URL) throws -> URL,
        volumeName: @escaping @Sendable (URL) -> String,
        now: @escaping @Sendable () -> Date = { Date() },
        replaceItem: @escaping @Sendable (URL, URL) throws -> Void = { original, temp in
            try FileReplacer.swapInPlace(original: original, with: temp)
        }
    ) {
        self.freeBytes = freeBytes
        self.hasTrash = hasTrash
        self.trash = trash
        self.volumeName = volumeName
        self.now = now
        self.replaceItem = replaceItem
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

private final class OptimizeEventSink: @unchecked Sendable {
    private let onEvent: (OptimizeEvent) -> Void

    init(_ onEvent: @escaping (OptimizeEvent) -> Void) {
        self.onEvent = onEvent
    }

    func emit(_ event: OptimizeEvent) {
        onEvent(event)
    }
}

public struct OptimizeRunner: Sendable {
    public var mkclean: any MkcleanRunning
    public var gate: VolumeReadGate
    public var inspector: CuesInspector
    public var environment: OptimizeEnvironment
    public var stop: OptimizeStop
    public var bridge: MkcleanFileBridge
    public var artifacts: MkcleanControl?

    public init(
        mkclean: any MkcleanRunning,
        gate: VolumeReadGate = VolumeReadGate(),
        inspector: CuesInspector = CuesInspector(),
        environment: OptimizeEnvironment,
        stop: OptimizeStop = OptimizeStop(),
        bridge: MkcleanFileBridge = .live,
        artifacts: MkcleanControl? = nil
    ) {
        self.mkclean = mkclean
        self.gate = gate
        self.inspector = inspector
        self.environment = environment
        self.stop = stop
        self.bridge = bridge
        self.artifacts = artifacts
    }

    public func run(
        files: [ScannedFile],
        originals: OriginalsMode,
        destination: AnotherFolderTarget? = nil,
        onEvent: @escaping (OptimizeEvent) -> Void
    ) {
        let sink = OptimizeEventSink(onEvent)
        let mkclean = self.mkclean
        let gate = self.gate
        let inspector = self.inspector
        let environment = self.environment
        let stop = self.stop
        let bridge = self.bridge
        let artifacts = self.artifacts
        let jobs = files.filter(\.isOptimizable)
        DispatchQueue.global(qos: .userInitiated).async {
            var optimized = 0
            var failed = 0
            var movedToTrash = false
            var usedOriginals = false
            var terminalSent = false
            #if os(macOS)
            let activityToken = ProcessInfo.processInfo.beginActivity(
                options: .userInitiated,
                reason: "Optimizing MKV files"
            )
            defer { ProcessInfo.processInfo.endActivity(activityToken) }
            #endif
            defer {
                if !terminalSent {
                    if stop.isRequested() {
                        terminalSent = true
                        sink.emit(.stopped(optimized: optimized, total: jobs.count))
                    } else {
                        sink.emit(
                            .finished(
                                optimized: optimized,
                                failed: failed,
                                total: jobs.count,
                                movedToTrash: movedToTrash,
                                usedOriginals: usedOriginals
                            )
                        )
                    }
                }
            }
            for job in jobs {
                sink.emit(.update(path: job.url.path, activity: .waiting))
            }
            for job in jobs {
                if stop.isRequested() {
                    terminalSent = true
                    sink.emit(.stopped(optimized: optimized, total: jobs.count))
                    return
                }
                sink.emit(.update(path: job.url.path, activity: .optimizing(nil)))
                let started = environment.now()
                let outcome = Self.process(
                    file: job,
                    originals: originals,
                    destination: destination,
                    mkclean: mkclean,
                    gate: gate,
                    inspector: inspector,
                    environment: environment,
                    stop: stop,
                    bridge: bridge,
                    artifacts: artifacts,
                    reportProgress: { progress in
                        sink.emit(.update(path: job.url.path, activity: .optimizing(progress)))
                    },
                    reportVerifying: {
                        sink.emit(.update(path: job.url.path, activity: .verifying))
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
                        sink.emit(.update(path: job.url.path, activity: .optimized))
                        let line = OptimizeLogLine(
                            name: job.name,
                            strategy: kind.rawValue,
                            result: "Optimized",
                            bytes: job.size,
                            seconds: seconds
                        )
                        DebugLog.shared.record(.mkv, line.message)
                        sink.emit(.log(line))
                    case let .failed(failure, strategy):
                        failed += 1
                        OptimizeFailureNote.record(fileName: job.name, tag: failure.tag)
                        sink.emit(.update(path: job.url.path, activity: .failed(failure)))
                        let line = OptimizeLogLine(
                            name: job.name,
                            strategy: strategy,
                            result: "Failed",
                            bytes: job.size,
                            seconds: seconds
                        )
                        DebugLog.shared.record(.mkv, line.message)
                        sink.emit(.log(line))
                    case .cancelled:
                        let line = OptimizeLogLine(
                            name: job.name,
                            strategy: Self.intendedStrategy(originals: originals, hasTrash: environment.hasTrash(job.url)),
                            result: "Cancelled",
                            bytes: job.size,
                            seconds: seconds
                        )
                        DebugLog.shared.record(.mkv, line.message)
                        sink.emit(.log(line))
                        terminalSent = true
                    sink.emit(.stopped(optimized: optimized, total: jobs.count))
                        return
                    }
                    if stop.isRequested() {
                        terminalSent = true
                    sink.emit(.stopped(optimized: optimized, total: jobs.count))
                        return
                    }
                }
                terminalSent = true
                sink.emit(
                    .finished(
                        optimized: optimized,
                        failed: failed,
                        total: jobs.count,
                        movedToTrash: movedToTrash,
                        usedOriginals: usedOriginals
                    )
                )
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
        destination: AnotherFolderTarget?,
        mkclean: any MkcleanRunning,
        gate: VolumeReadGate,
        inspector: CuesInspector,
        environment: OptimizeEnvironment,
        stop: OptimizeStop,
        bridge: MkcleanFileBridge,
        artifacts: MkcleanControl?,
        reportProgress: @escaping @Sendable (OptimizeProgress) -> Void,
        reportVerifying: @escaping @Sendable () -> Void
    ) -> StepOutcome {
        let strategy = intendedStrategy(originals: originals, hasTrash: environment.hasTrash(file.url))
        let volumeKind = gate.decision(for: file.url.path).kind
        do {
            let kind = try gate.withPermit(for: file.url.path) {
                try runFile(
                    file: file,
                    originals: originals,
                    destination: destination,
                    mkclean: mkclean,
                    inspector: inspector,
                    environment: environment,
                    stop: stop,
                    volumeKind: volumeKind,
                    bridge: bridge,
                    artifacts: artifacts,
                    reportProgress: reportProgress,
                    reportVerifying: reportVerifying
                )
            }
            return .optimized(kind)
        } catch is MojaveCancelled {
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
        destination: AnotherFolderTarget?,
        mkclean: any MkcleanRunning,
        inspector: CuesInspector,
        environment: OptimizeEnvironment,
        stop: OptimizeStop,
        volumeKind: VolumeKind,
        bridge: MkcleanFileBridge,
        artifacts: MkcleanControl?,
        reportProgress: @escaping @Sendable (OptimizeProgress) -> Void,
        reportVerifying: @escaping @Sendable () -> Void
    ) throws -> ReplaceKind {
        if stop.isAborting() { throw MojaveCancelled() }
        guard FileManager.default.fileExists(atPath: file.url.path) else {
            throw OptimizeFailure.shareDropped(volume: environment.volumeName(file.url))
        }
        if originals == .chosenFolder {
            try prepareChosenFolder(
                file: file,
                destination: destination,
                freeBytes: environment.freeBytes,
                volumeName: environment.volumeName
            )
        }
        let needed = OptimizeSpace.bytesNeeded(largestFile: file.size)
        if let free = environment.freeBytes(file.url), free < needed {
            throw OptimizeFailure.diskFull(volume: environment.volumeName(file.url))
        }
        let work: MkcleanWorkFiles
        do {
            work = try MkcleanAliases.prepare(
                source: file.url,
                link: bridge.link,
                copy: bridge.copy,
                freeBytes: environment.freeBytes,
                fileSize: file.size
            )
        } catch MkcleanAliasError.copyNeedsSpace {
            throw OptimizeFailure.diskFull(volume: environment.volumeName(file.url))
        }
        let temp = work.output
        artifacts?.noteArtifacts(inputAlias: work.inputAlias, tempOutput: temp)
        defer {
            MkcleanAliases.removeQuietly(work.inputAlias)
            if FileManager.default.fileExists(atPath: temp.path) {
                try? FileManager.default.removeItem(at: temp)
            }
            artifacts?.clearArtifacts()
        }
        if FileManager.default.fileExists(atPath: temp.path) {
            try? FileManager.default.removeItem(at: temp)
        }
        let before = try? FileManager.default.attributesOfItem(atPath: file.url.path)
        let sizeBefore = (before?[.size] as? NSNumber)?.int64Value
        let modifiedBefore = before?[.modificationDate] as? Date

        let clock = OptimizePassClock(name: file.name, kind: volumeKind, started: environment.now())
        let result: MkcleanRunResult
        do {
            defer {
                DebugLog.shared.record(.mkv, clock.fileLine(at: environment.now()))
            }
            result = try mkclean.run(input: work.input, output: temp) { progress in
                reportProgress(progress)
                for line in clock.note(progress, now: environment.now()) {
                    DebugLog.shared.record(.mkv, line)
                }
            }
        } catch is MojaveCancelled {
            throw MojaveCancelled()
        } catch is MkcleanStalled {
            throw OptimizeFailure.timedOut()
        } catch {
            if !FileManager.default.fileExists(atPath: file.url.path) {
                throw OptimizeFailure.shareDropped(volume: environment.volumeName(file.url))
            }
            throw OptimizeFailure.mkclean(code: -1)
        }
        if stop.isAborting() { throw MojaveCancelled() }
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
        if stop.isAborting() { throw MojaveCancelled() }
        do {
            return try FileReplacer.replace(
                original: file.url,
                temp: temp,
                originals: originals,
                hasTrash: environment.hasTrash(file.url),
                trash: environment.trash,
                replaceItem: environment.replaceItem,
                destination: originals == .chosenFolder ? destination : nil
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
            if originals == .chosenFolder {
                let name = destination.map { AnotherFolderMove.displayName(of: $0.chosenFolder) } ?? "another folder"
                throw OptimizeFailure.anotherFolderMoveFailed(displayName: name, reason: error.reason)
            }
            let place = originals == .trash ? "the Trash" : "Originals"
            throw OptimizeFailure.couldNotMove(destination: place, reason: error.reason)
        }
    }

    /// Fails the row before mkclean when the chosen folder cannot take this file.
    private static func prepareChosenFolder(
        file: ScannedFile,
        destination: AnotherFolderTarget?,
        freeBytes: (URL) -> Int64?,
        volumeName: (URL) -> String
    ) throws {
        guard let destination else {
            throw OptimizeFailure.anotherFolderMoveFailed(
                displayName: "another folder",
                reason: "No folder is chosen for originals."
            )
        }
        let name = AnotherFolderMove.displayName(of: destination.chosenFolder)
        var isDirectory: ObjCBool = false
        let present = FileManager.default.fileExists(
            atPath: destination.chosenFolder.path,
            isDirectory: &isDirectory
        )
        guard present, isDirectory.boolValue else {
            throw OptimizeFailure.anotherFolderUnavailable(displayName: name)
        }
        guard destination.destination(for: file.url) != nil else {
            throw OptimizeFailure.anotherFolderMoveFailed(
                displayName: name,
                reason: "The file is not inside the scanned folder."
            )
        }
        let crossVolume = !AnotherFolderMove.sameVolume(file.url, destination.chosenFolder)
        if crossVolume, let free = freeBytes(destination.chosenFolder), free < file.size {
            throw OptimizeFailure.diskFull(volume: volumeName(destination.chosenFolder))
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
    /// Puts the temp's bytes at the original path.
    /// Linux writes into the existing inode, so a hard-linked ASCII alias still names the file the user keeps.
    /// Public so the default `replaceItem` closure can call it. Default arguments may only reference public symbols.
    public static func swapInPlace(original: URL, with temp: URL) throws {
        #if os(macOS)
        _ = try FileManager.default.replaceItemAt(original, withItemAt: temp)
        #else
        try PosixReplace.replaceKeepingInode(from: temp, onto: original)
        #endif
    }

    public static func replace(
        original: URL,
        temp: URL,
        originals: OriginalsMode,
        hasTrash: Bool,
        trash: @Sendable (URL) throws -> URL,
        replaceItem: @Sendable (URL, URL) throws -> Void,
        destination: AnotherFolderTarget? = nil,
        sameVolume: @Sendable (URL, URL) -> Bool = { FileReplacer.sameVolume($0, $1) },
        copyItem: (URL, URL) throws -> Void = { try FileManager.default.copyItem(at: $0, to: $1) },
        moveItem: (URL, URL) throws -> Void = { try FileManager.default.moveItem(at: $0, to: $1) }
    ) throws -> ReplaceKind {
        if originals == .chosenFolder {
            guard let destination else {
                try? FileManager.default.removeItem(at: temp)
                throw ReplaceFailure(reason: "No folder is chosen for originals.")
            }
            try replaceInChosenFolder(
                original: original,
                temp: temp,
                destination: destination,
                sameVolume: sameVolume,
                copyItem: copyItem,
                moveItem: moveItem,
                replaceItem: replaceItem
            )
            return .anotherFolder
        }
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

    /// Default volume check for `replace`. Public so that default argument can reference it.
    public static func sameVolume(_ lhs: URL, _ rhs: URL) -> Bool {
        AnotherFolderMove.sameVolume(lhs, rhs)
    }

    private static func replaceInChosenFolder(
        original: URL,
        temp: URL,
        destination: AnotherFolderTarget,
        sameVolume: (URL, URL) -> Bool,
        copyItem: (URL, URL) throws -> Void,
        moveItem: (URL, URL) throws -> Void,
        replaceItem: (URL, URL) throws -> Void
    ) throws {
        let displayName = AnotherFolderMove.displayName(of: destination.chosenFolder)
        guard let planned = destination.destination(for: original) else {
            try? FileManager.default.removeItem(at: temp)
            throw OptimizeFailure.anotherFolderMoveFailed(
                displayName: displayName,
                reason: "The file is not inside the scanned folder."
            )
        }
        let directory = planned.deletingLastPathComponent()
        guard let relative = AnotherFolderMove.relativeComponents(from: destination.chosenFolder, to: directory) else {
            try? FileManager.default.removeItem(at: temp)
            throw OptimizeFailure.anotherFolderMoveFailed(
                displayName: displayName,
                reason: "The destination path left the chosen folder."
            )
        }
        do {
            try AnotherFolderMove.perform(
                original: original,
                temp: temp,
                chosenFolder: destination.chosenFolder,
                relativeDirectory: relative,
                fileName: planned.lastPathComponent,
                displayName: displayName,
                sameVolume: sameVolume,
                copyItem: copyItem,
                moveItem: moveItem,
                replaceItem: replaceItem
            )
        } catch let error as AnotherFolderMoveError {
            switch error {
            case .destinationMissing(let name):
                throw OptimizeFailure.anotherFolderUnavailable(displayName: name)
            case .failed(let name, let reason):
                throw OptimizeFailure.anotherFolderMoveFailed(displayName: name, reason: reason)
            }
        }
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
    /// Copies `source` onto the inode already at `destination`, then removes `source`.
    /// `rename(2)` would leave a new inode at that path and break the alias hard link.
    static func replaceKeepingInode(from source: URL, onto destination: URL) throws {
        try source.withUnsafeFileSystemRepresentation { sourcePath in
            guard let sourcePath else {
                throw ReplaceFailure(reason: "The file path could not be read.")
            }
            try destination.withUnsafeFileSystemRepresentation { destinationPath in
                guard let destinationPath else {
                    throw ReplaceFailure(reason: "The file path could not be read.")
                }
                if copyOntoExistingInode(from: sourcePath, onto: destinationPath) != 0 {
                    throw ReplaceFailure(reason: String(cString: strerror(errno)))
                }
            }
        }
    }

    private static func copyOntoExistingInode(
        from source: UnsafePointer<CChar>,
        onto destination: UnsafePointer<CChar>
    ) -> Int32 {
        let input = open(source, O_RDONLY)
        if input < 0 { return -1 }
        let output = open(destination, O_WRONLY | O_TRUNC)
        if output < 0 {
            return closeAndFail(input)
        }
        let capacity = 1 << 20
        let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: capacity)
        defer { buffer.deallocate() }
        var ok = true
        while ok {
            let amount = read(input, buffer, capacity)
            if amount < 0 {
                if errno == EINTR { continue }
                ok = false
                break
            }
            if amount == 0 { break }
            if writeAll(fd: output, buffer: buffer, count: amount) == false {
                ok = false
                break
            }
        }
        if ok, fsync(output) != 0 {
            ok = false
        }
        let saved = errno
        _ = close(output)
        _ = close(input)
        if ok == false {
            errno = saved
            return -1
        }
        if unlink(source) != 0 { return -1 }
        return 0
    }

    private static func writeAll(fd: Int32, buffer: UnsafeMutablePointer<UInt8>, count: Int) -> Bool {
        var offset = 0
        while offset < count {
            let wrote = write(fd, buffer.advanced(by: offset), count - offset)
            if wrote < 0 {
                if errno == EINTR { continue }
                return false
            }
            if wrote == 0 {
                errno = EIO
                return false
            }
            offset += wrote
        }
        return true
    }

    private static func closeAndFail(_ fd: Int32) -> Int32 {
        let saved = errno
        _ = close(fd)
        errno = saved
        return -1
    }
}
#endif
