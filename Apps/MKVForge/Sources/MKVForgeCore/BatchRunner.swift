import Foundation
import MediaCore

// Running Split and Remux (issue #3; docs/scaffold.md, MKVToolNix Integration; Phase 3
// research). Rules:
// - One mux at a time when "Two files at a time" is off, in queue order, plus a
//   one-ahead precheck: after a mux starts, the next file is checked during that mux.
//   Its mux starts only after this mux has finished and its own precheck has passed.
//   The next precheck waits until that mux has started. When the setting is on, at
//   most two muxes run at once on an SSD, still one precheck ahead, still in queue
//   order. A hard disk, a network share, or an unknown volume still reads one file
//   at a time. Folder scans stay at their own probe cap and do not use this gate.
//   A failed precheck never muxes. Later files still mux, and a mux does not enter
//   mkvmerge until every earlier mux has entered, so a fast failure cannot start
//   a later file first. A failed file doesn't stop the batch. Two jobs that share
//   an output never mux together.
// - Right before each file: the Output folder must still exist (mkvmerge would silently
//   create a missing one and exit 0, L29), the inputs must still exist, the output must
//   still be absent, and a fresh `mkvmerge -J` must match the scan. Otherwise the row
//   fails and mkvmerge doesn't run.
// - mkvmerge writes to the hidden temp name (`TempOutput`); a stale temp with that name is
//   replaced. Exit 0 or 1 with the temp present renames it to the output with
//   `FileManager.moveItem`, which refuses to replace an existing file. Everything else
//   deletes the temp. Existing files are never overwritten.
// - Exit 0 = Done, 1 = Done · warning, 2 = Failed. Any other code (a signal) is Failed.
// - Cancel (`requestStop`) lets in-flight muxes finish and starts no new mux. It cancels
//   an in-flight precheck; a job that never muxed stays not run. Cancelling the Swift
//   task (a hard stop, such as quitting) kills every mkvmerge child (mux and `-J`)
//   through `MKVMergeLiveRun` and `ToolCommand`, deletes each temp, and marks each
//   mux row cancelled (L5). Immediate stop marks those rows not run.
// - Immediate cancel (`requestImmediateStop`, then cancel that same task) is the quit
//   hard stop without quitting: the temp (the partial output) is deleted, finished
//   files stay, and the stopped row is `.notRun` (Ready), not `.canceled`.
// - Mux runs through `MKVMergeLiveRun` (live `#GUI#progress`, UTF-8 locale). Identify
//   uses `ToolCommand`. Warning and error lines are on standard output, so they're
//   logged here (L28).
// - The mux process is `mkvmerge --gui-mode`. That flag is not added to `mkvmerge -J`
//   or `--version`. `#GUI#progress` becomes a throttled ETA on the batch caption.
//   The throttle uses the runner's wall clock. Elapsed stays the mux time on the sample.

/// Runs mkvmerge with arguments. The app uses `MKVMergeProcess`; tests use a fake.
/// `onProgress` is each mux percent (0...100) from `#GUI#progress`.
public protocol MKVMergeRunning: Sendable {
    func run(_ arguments: [String], onProgress: @escaping @Sendable (Int) -> Void) async throws -> ToolCommandResult
}

/// The installed mkvmerge, run through `MKVMergeLiveRun` (live progress, cancel, UTF-8 locale).
public struct MKVMergeProcess: MKVMergeRunning {
    public let executable: String

    public init(executable: String) {
        self.executable = executable
    }

    /// `--gui-mode` is prepended here, not in `MKVMergeCommand`. Identify and version
    /// do not use this type.
    static func muxArguments(_ arguments: [String]) -> [String] {
        ["--gui-mode"] + arguments
    }

    public func run(_ arguments: [String], onProgress: @escaping @Sendable (Int) -> Void) async throws -> ToolCommandResult {
        let parser = GUIParserBox()
        // Captured here, on the mux task. Live run calls it from the process thread
        // after `Process.run()`, where the task-local value is not visible.
        let note = MuxEntry.note
        do {
            return try await MKVMergeLiveRun.run(executable: executable, arguments: Self.muxArguments(arguments), onStart: note, onStdoutLine: { line in
                if let percent = parser.percent(in: line) {
                    onProgress(percent)
                }
            })
        } catch {
            note?()
            throw error
        }
    }
}

/// One stdout reader mutates the parser. The lock keeps that off the runner's task.
private final class GUIParserBox: @unchecked Sendable {
    private let lock = NSLock()
    private var parser = MKVMergeGUIParser()

    func percent(in line: String) -> Int? {
        lock.lock()
        defer { lock.unlock() }
        return parser.progressPercent(in: line)
    }
}

/// What the runner reports while it works.
public enum RunEvent: Equatable, Sendable {
    /// `index` counts from 1.
    case started(id: String, index: Int, total: Int)
    case finished(id: String, status: JobStatus)
    /// The caption under the batch bar. Empty hides it. Throttled to about 10 a second.
    case progress(caption: String)
    case batchFinished(BatchSummary)
}

public final class BatchRunner: Sendable {
    private let tool: any MKVMergeRunning
    private let identifier: any TrackIdentifying
    private let stopFlag = StopFlag()
    /// ETA clock. Tests pass a fixed clock; the app uses the wall clock.
    private let clock: @Sendable () -> Date
    /// In-flight precheck and mux tasks. Cancel reaches them from any thread.
    private let wave = WaveTasks()
    /// Serializes mux reads on a slow volume. SSD stays at the mux cap above.
    private let readGate: VolumeReadGate

    public init(
        tool: any MKVMergeRunning,
        identifier: any TrackIdentifying,
        clock: @escaping @Sendable () -> Date = { Date() },
        readGate: VolumeReadGate = VolumeReadGate()
    ) {
        self.tool = tool
        self.identifier = identifier
        self.clock = clock
        self.readGate = readGate
    }

    /// The installed mkvmerge for both running and identifying.
    public convenience init(executable: String, clock: @escaping @Sendable () -> Date = { Date() }) {
        self.init(tool: MKVMergeProcess(executable: executable), identifier: MKVMergeIdentifier(executable: executable), clock: clock)
    }

    /// Cancel: finish the in-flight muxes, then stop. A precheck that has not muxed
    /// is cancelled and that row stays not run. Safe from any thread.
    public func requestStop() {
        stopFlag.set()
        wave.cancelPrecheck()
    }

    /// Immediate cancel. Pair this with cancelling the task that is inside `run`,
    /// the same way Quit kills mkvmerge. Kills every in-flight mux and precheck.
    /// Safe to call twice. Safe from any thread.
    public func requestImmediateStop() {
        stopFlag.setImmediate()
        wave.cancelAll()
    }

    public var isStopRequested: Bool { stopFlag.isSet }

    /// Runs `jobs` and returns the summary. `flaggedCount` is the scan's flagged rows,
    /// for the summary. `twoFilesAtATime` raises the mux cap from 1 to 2. The one-ahead
    /// precheck runs either way. `onEvent` may arrive from the runner's task or, for a
    /// progress caption, from the tool's stdout reader. When two muxes run, only the
    /// lower queue index publishes that caption.
    @discardableResult
    public func run(
        _ jobs: [RunJob],
        flaggedCount: Int,
        twoFilesAtATime: Bool = false,
        onEvent: @escaping @Sendable (RunEvent) -> Void = { _ in }
    ) async -> BatchSummary {
        stopFlag.clear()
        wave.reset()
        let cap = twoFilesAtATime ? 2 : 1
        let mode = jobs.first?.mode ?? .split
        var summary = BatchSummary(mode: mode, filesInRun: jobs.count, flagged: flaggedCount)
        var finishedDurations: [TimeInterval] = []
        let modeName = mode == .split ? "Split" : "Remux"
        DebugLog.shared.record(.queue, "Run \(modeName) started: \(jobs.count) files")
        DebugLog.shared.record(.queue, "mux workers \(cap)")
        for line in VolumeReadLog.lines(for: jobs.map(\.sourcePath), classifier: readGate.classifier) {
            DebugLog.shared.record(.queue, line)
        }
        let (notices, continuation) = AsyncStream<WaveNotice>.makeStream()
        var iterator = notices.makeAsyncIterator()
        let muxOrder = MuxStartOrder()
        var phase = Array(repeating: WavePhase.pending, count: jobs.count)
        var recorded = Array(repeating: false, count: jobs.count)
        var hardStop = false

        func muxingCount() -> Int {
            phase.reduce(into: 0) { count, item in if case .muxing = item { count += 1 } }
        }

        func outputBusy(_ path: String) -> Bool {
            for (offset, item) in phase.enumerated() {
                if case .muxing = item, jobs[offset].outputPath == path { return true }
            }
            return false
        }

        func isBusy() -> Bool {
            phase.contains { phase in
                if case .prechecking = phase { return true }
                if case .muxing = phase { return true }
                return false
            }
        }

        func mark(_ offset: Int, _ status: JobStatus) {
            guard !recorded[offset] else { return }
            recorded[offset] = true
            phase[offset] = .settled
            log(status, index: offset + 1, total: jobs.count)
            summary.record(status)
            if status == .notRun || status == .canceled { summary.stopped = true }
            onEvent(.finished(id: jobs[offset].id, status: status))
        }

        func settleLeftovers() {
            for offset in jobs.indices where !recorded[offset] {
                mark(offset, .notRun)
            }
        }

        func startMux(_ offset: Int) {
            phase[offset] = .muxing
            let index = offset + 1
            let job = jobs[offset]
            wave.beginMux(index)
            let publisher = ETAPublisher(
                finished: finishedDurations,
                queuedAfterCurrent: jobs.count - index,
                isCancelled: { [stopFlag] in stopFlag.isSet },
                onEvent: { [wave] event in
                    guard wave.isLead(index) else { return }
                    onEvent(event)
                },
                clock: clock
            )
            // Tickets are dense and issued in queue order. The task waits until the
            // previous mux has entered mkvmerge, then releases the next one from
            // inside that call (see `MuxEntry`). Creating the task is not "started":
            // a later task can be scheduled first when a middle precheck fails fast.
            let ticket = muxOrder.issue()
            let task: Task<Void, Never> = Task {
                await muxOrder.wait(ticket)
                let release: @Sendable () -> Void = { muxOrder.entered(ticket) }
                let tick: MuxTick
                do {
                    let status = try await MuxEntry.$note.withValue(release) {
                        try await self.execute(job, sourceTracks: job.sourceInfo.tracks, publisher: publisher)
                    }
                    release()
                    tick = .finished(status, publisher.muxDuration)
                } catch is CancellationError {
                    release()
                    tick = .cancelled(publisher.muxDuration)
                } catch {
                    release()
                    tick = .finished(.failed(reason: "mkvmerge could not be started", detail: error.localizedDescription), publisher.muxDuration)
                }
                continuation.yield(.mux(offset: offset, result: tick))
            }
            wave.storeMux(offset, task)
        }

        func startReadyMuxes() {
            for offset in jobs.indices {
                switch phase[offset] {
                case .muxing, .settled:
                    continue
                case .pending, .prechecking:
                    return
                case .ready:
                    if muxingCount() >= cap { return }
                    if outputBusy(jobs[offset].outputPath) { return }
                    startMux(offset)
                }
            }
        }

        func startPrecheckIfNeeded() {
            var candidate: Int?
            for offset in jobs.indices {
                switch phase[offset] {
                case .muxing, .settled:
                    continue
                case .prechecking, .ready:
                    return
                case .pending:
                    candidate = offset
                }
                if candidate != nil { break }
            }
            guard let offset = candidate else { return }
            let overlapped = muxingCount() > 0
            phase[offset] = .prechecking
            let job = jobs[offset]
            let index = offset + 1
            onEvent(.started(id: job.id, index: index, total: jobs.count))
            DebugLog.shared.record(.work, "File \(index) of \(jobs.count) started")
            if overlapped {
                DebugLog.shared.record(.queue, "mux workers \(cap)")
            }
            let task: Task<Void, Never> = Task {
                let tick: PrecheckTick
                do {
                    if let failure = try await self.precheck(job) {
                        tick = .failed(failure)
                    } else if self.stopFlag.isSet || Task.isCancelled {
                        tick = .cancelled
                    } else {
                        tick = .passed
                    }
                } catch is CancellationError {
                    tick = .cancelled
                } catch {
                    tick = .failed(.failed(reason: "mkvmerge could not be started", detail: error.localizedDescription))
                }
                continuation.yield(.precheck(offset: offset, result: tick))
            }
            wave.storePrecheck(task)
        }

        func apply(_ notice: WaveNotice) {
            switch notice {
            case let .precheck(offset, result):
                guard !recorded[offset] else { return }
                switch result {
                case .passed:
                    phase[offset] = .ready
                case let .failed(status):
                    mark(offset, status)
                case .cancelled:
                    mark(offset, .notRun)
                }
            case let .mux(offset, result):
                wave.endMux(offset + 1)
                guard !recorded[offset] else { return }
                switch result {
                case let .finished(status, duration):
                    if let duration { finishedDurations.append(duration) }
                    mark(offset, status)
                case let .cancelled(duration):
                    if let duration { finishedDurations.append(duration) }
                    // A hard stop marks the mux row cancelled. Immediate stop puts it back to Ready.
                    let status: JobStatus = stopFlag.isImmediate ? .notRun : .canceled
                    if status == .canceled { hardStop = true }
                    mark(offset, status)
                    wave.cancelAll()
                }
            }
        }

        while recorded.contains(false) {
            if Task.isCancelled { hardStop = true }
            let stopping = stopFlag.isSet || hardStop
            if stopFlag.isImmediate || hardStop {
                wave.cancelAll()
            } else if stopFlag.isSet {
                wave.cancelPrecheck()
            }
            if !stopping {
                startReadyMuxes()
                startPrecheckIfNeeded()
            }
            if !recorded.contains(false) { break }
            if !isBusy() {
                settleLeftovers()
                break
            }
            guard let notice = await iterator.next() else {
                settleLeftovers()
                break
            }
            apply(notice)
        }
        // In-flight mux tasks delete their own temps once they see the cancel, but
        // that work is unstructured. On Linux the cancelled run can settle and return
        // before the second task runs `removeIfPresent`, leaving a partial behind.
        // Cancel again (a task that started after the last `cancelAll` is stored by
        // now), wait until those tasks finish, then delete every temp on this task.
        if stopFlag.isImmediate || hardStop || Task.isCancelled {
            hardStop = true
            await wave.cancelAndWait()
            for job in jobs {
                removeIfPresent(job.tempPath)
            }
        }
        continuation.finish()
        wave.reset()
        if stopFlag.isSet || hardStop { summary.stopped = true }
        DebugLog.shared.record(.queue, "Run \(modeName) \(summary.stopped ? "stopped" : "finished"): \(summary.text)")
        onEvent(.batchFinished(summary))
        return summary
    }

    // MARK: One file

    /// Pre-checks, then mkvmerge. Throws only `CancellationError` (a hard stop).
    func runOne(_ job: RunJob, publisher: ETAPublisher? = nil) async throws -> JobStatus {
        if let failure = try await precheck(job) { return failure }
        return try await execute(job, sourceTracks: job.sourceInfo.tracks, publisher: publisher)
    }

    /// Nil when the job can run. Otherwise the Failed status it gets instead.
    func precheck(_ job: RunJob) async throws -> JobStatus? {
        let files = FileManager.default
        var isFolder: ObjCBool = false
        if !files.fileExists(atPath: job.outputFolder, isDirectory: &isFolder) || !isFolder.boolValue {
            return .failed(
                reason: "Output folder is missing",
                detail: "The Output folder \(job.outputFolder) isn't there anymore (unplugged drive, or renamed?). mkvmerge would create it again, so this file didn't run. Choose the folder again, then scan."
            )
        }
        var inputs = [(job.sourcePath, job.sourceInfo)]
        if let mka = job.mkaPath, let info = job.mkaInfo { inputs.append((mka, info)) }
        for (path, _) in inputs where !files.fileExists(atPath: path) {
            let name = (path as NSString).lastPathComponent
            return .failed(reason: "\(name) is missing", detail: "\(name) was moved or deleted after the scan. Scan again.")
        }
        if files.fileExists(atPath: job.outputPath) {
            let issue = ScanIssue.outputExists(fileName: job.outputName)
            return .failed(reason: issue.reason, detail: issue.detail)
        }
        for (path, scanned) in inputs {
            let probe: MediaProbe
            do {
                probe = try await identifier.identify(path)
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                return .failed(reason: "mkvmerge could not be started", detail: error.localizedDescription)
            }
            try Task.checkCancellation()
            if probe != .readable(scanned) {
                let name = (path as NSString).lastPathComponent
                return .failed(
                    reason: "Changed since the scan. Scan again.",
                    detail: "\(name) changed after the scan: its tracks are different now, or mkvmerge can't read it. Scan again before running it."
                )
            }
        }
        return nil
    }

    /// Writes the temp file with mkvmerge and renames it on success. `sourceTracks` are
    /// the source's tracks (the video's, for Remux). No pre-checks.
    func execute(_ job: RunJob, sourceTracks: [TrackInfo], publisher: ETAPublisher? = nil) async throws -> JobStatus {
        let files = FileManager.default
        let temp = job.tempPath
        removeIfPresent(temp)
        let arguments: [String]
        do {
            switch job.mode {
            case .split:
                arguments = try MKVMergeCommand.split(source: job.sourcePath, output: temp, tracks: sourceTracks)
            case .remux:
                arguments = try MKVMergeCommand.remux(video: job.sourcePath, mka: job.mkaPath ?? "", output: temp, videoTracks: sourceTracks)
            }
        } catch {
            return .failed(reason: "Couldn't build the mkvmerge command", detail: error.localizedDescription)
        }

        let result: ToolCommandResult
        let started = publisher == nil ? nil : clock()
        let readClock = clock
        do {
            let source = job.sourcePath
            result = try await readGate.withPermit(for: source) {
                try await self.tool.run(arguments) { percent in
                    guard let publisher, let started else { return }
                    publisher.receive(percent: percent, elapsed: readClock().timeIntervalSince(started))
                }
            }
        } catch is CancellationError {
            removeIfPresent(temp)
            throw CancellationError()
        } catch {
            removeIfPresent(temp)
            return .failed(reason: "mkvmerge could not be started", detail: error.localizedDescription)
        }
        if let publisher, let started {
            publisher.noteDuration(readClock().timeIntervalSince(started))
        }
        if Task.isCancelled {
            removeIfPresent(temp)
            throw CancellationError()
        }

        let output = MKVMergeOutput(result: result)
        for line in output.warnings + output.errors {
            DebugLog.shared.record(.tool, "mkvmerge said \(Self.cut(line))", isError: line.hasPrefix("Error:"))
        }
        switch result.status {
        case 0, 1:
            guard files.fileExists(atPath: temp) else {
                return .failed(reason: "mkvmerge finished but wrote no file", detail: output.rawText)
            }
            do {
                try files.moveItem(atPath: temp, toPath: job.outputPath)
            } catch {
                removeIfPresent(temp)
                if files.fileExists(atPath: job.outputPath) {
                    let issue = ScanIssue.outputExists(fileName: job.outputName)
                    return .failed(reason: issue.reason, detail: issue.detail + " It appeared while this file was running, so the new copy was deleted.")
                }
                return .failed(reason: "Couldn't rename the finished file", detail: error.localizedDescription)
            }
            return result.status == 0 ? .done(outputPath: job.outputPath) : .doneWithWarning(outputPath: job.outputPath, warnings: output.warnings)
        case 2:
            removeIfPresent(temp)
            return .failed(reason: output.failureReason(status: 2), detail: output.rawText)
        default:
            removeIfPresent(temp)
            return .failed(reason: "mkvmerge stopped unexpectedly (code \(result.status))", detail: output.rawText)
        }
    }

    private func removeIfPresent(_ path: String) {
        let files = FileManager.default
        guard files.fileExists(atPath: path) else { return }
        do {
            try files.removeItem(atPath: path)
        } catch {
            DebugLog.shared.record(.error, "Couldn't delete a temp file: \(error.localizedDescription)", isError: true)
        }
    }

    private func log(_ status: JobStatus, index: Int, total: Int) {
        let prefix = "File \(index) of \(total)"
        switch status {
        case .done: DebugLog.shared.record(.work, "\(prefix) done")
        case let .doneWithWarning(_, warnings): DebugLog.shared.record(.work, "\(prefix) done with \(warnings.count) warning(s)")
        case let .failed(reason, _): DebugLog.shared.record(.error, "\(prefix) failed: \(Self.cut(reason))", isError: true)
        case .canceled: DebugLog.shared.record(.work, "\(prefix) cancelled (hard stop)")
        case .notRun, .waiting, .working: break
        }
    }

    static func cut(_ text: String, limit: Int = 2000) -> String {
        text.count <= limit ? text : String(text.prefix(limit)) + "…"
    }
}

/// Turns mux percents into a throttled ETA caption. One instance per file.
final class ETAPublisher: @unchecked Sendable {
    private let lock = NSLock()
    private var eta = RunETA()
    private let finished: [TimeInterval]
    private let queuedAfterCurrent: Int
    private let isCancelled: @Sendable () -> Bool
    private let onEvent: @Sendable (RunEvent) -> Void
    private let clock: @Sendable () -> Date
    private var duration: TimeInterval?

    init(
        finished: [TimeInterval],
        queuedAfterCurrent: Int,
        isCancelled: @escaping @Sendable () -> Bool,
        onEvent: @escaping @Sendable (RunEvent) -> Void,
        clock: @escaping @Sendable () -> Date
    ) {
        self.finished = finished
        self.queuedAfterCurrent = queuedAfterCurrent
        self.isCancelled = isCancelled
        self.onEvent = onEvent
        self.clock = clock
    }

    func receive(percent: Int, elapsed: TimeInterval) {
        let sample = RunETA.Sample(
            percent: percent,
            elapsed: elapsed,
            finishedDurations: finished,
            queuedAfterCurrent: queuedAfterCurrent,
            cancelled: isCancelled()
        )
        // `elapsed` is only the sample. The throttle needs a wall clock: a burst
        // that shares one elapsed used to collapse onto one date and drop every
        // sentence after the first, then force-hide at 100%.
        let now = clock()
        lock.lock()
        let event = eta.event(for: sample, at: now)
        lock.unlock()
        if let event {
            onEvent(event)
        }
    }

    func noteDuration(_ value: TimeInterval) {
        lock.lock()
        duration = value
        lock.unlock()
    }

    var muxDuration: TimeInterval? {
        lock.lock()
        defer { lock.unlock() }
        return duration
    }
}

/// Set by `BatchRunner` around `tool.run`. The tool calls `noteStarted` once the
/// mux has actually begun so the next file may enter mkvmerge. Nil outside a batch mux.
enum MuxEntry {
    @TaskLocal static var note: (@Sendable () -> Void)?

    static func noteStarted() {
        note?()
    }
}

/// Dense tickets so mux N cannot enter mkvmerge until mux N-1 has. A precheck
/// failure never takes a ticket, which keeps the sequence gap-free.
private final class MuxStartOrder: @unchecked Sendable {
    private let lock = NSLock()
    private var nextTicket = 0
    /// Highest ticket that has entered mkvmerge, or -1 before the first.
    private var enteredTicket = -1
    private var waiters: [Int: CheckedContinuation<Void, Never>] = [:]

    func issue() -> Int {
        lock.lock()
        defer { lock.unlock() }
        let ticket = nextTicket
        nextTicket += 1
        return ticket
    }

    func wait(_ ticket: Int) async {
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            lock.lock()
            if enteredTicket >= ticket - 1 {
                lock.unlock()
                cont.resume()
                return
            }
            waiters[ticket] = cont
            lock.unlock()
        }
    }

    /// Idempotent. Wakes the next ticket, if it is already waiting.
    func entered(_ ticket: Int) {
        lock.lock()
        guard ticket == enteredTicket + 1 else {
            lock.unlock()
            return
        }
        enteredTicket = ticket
        let next = waiters.removeValue(forKey: ticket + 1)
        lock.unlock()
        next?.resume()
    }
}

private enum WavePhase {
    case pending
    case prechecking
    case ready
    case muxing
    case settled
}

private enum PrecheckTick: Sendable {
    case passed
    case failed(JobStatus)
    case cancelled
}

private enum MuxTick: Sendable {
    case finished(JobStatus, TimeInterval?)
    case cancelled(TimeInterval?)
}

private enum WaveNotice: Sendable {
    case precheck(offset: Int, result: PrecheckTick)
    case mux(offset: Int, result: MuxTick)
}

/// Handles for the one precheck and the muxes that are running. Safe from any thread.
private final class WaveTasks: @unchecked Sendable {
    private let lock = NSLock()
    private var precheck: Task<Void, Never>?
    private var muxes: [Int: Task<Void, Never>] = [:]
    /// 1-based queue indexes whose mux has started and not yet reported back.
    private var muxingIndices: Set<Int> = []

    func reset() {
        cancelAll()
        lock.lock()
        precheck = nil
        muxes.removeAll()
        muxingIndices.removeAll()
        lock.unlock()
    }

    func storePrecheck(_ task: Task<Void, Never>) {
        lock.lock()
        precheck = task
        lock.unlock()
    }

    func storeMux(_ offset: Int, _ task: Task<Void, Never>) {
        lock.lock()
        muxes[offset] = task
        lock.unlock()
    }

    func beginMux(_ index: Int) {
        lock.lock()
        muxingIndices.insert(index)
        lock.unlock()
    }

    func endMux(_ index: Int) {
        lock.lock()
        muxingIndices.remove(index)
        lock.unlock()
    }

    /// The progress caption belongs to the lower queue index while two muxes run.
    func isLead(_ index: Int) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard let lead = muxingIndices.min() else { return false }
        return lead == index
    }

    func cancelPrecheck() {
        lock.lock()
        let task = precheck
        lock.unlock()
        task?.cancel()
    }

    func cancelAll() {
        let (precheckTask, muxTasks) = snapshot()
        precheckTask?.cancel()
        for task in muxTasks { task.cancel() }
    }

    /// Cancels every in-flight precheck and mux, then waits until those tasks have
    /// finished. `run` uses this before it deletes temps so a partial cannot be
    /// recreated after the delete, and cannot outlive the batch.
    func cancelAndWait() async {
        let (precheckTask, muxTasks) = snapshot()
        precheckTask?.cancel()
        for task in muxTasks { task.cancel() }
        if let precheckTask {
            await precheckTask.value
        }
        for task in muxTasks {
            await task.value
        }
    }

    private func snapshot() -> (Task<Void, Never>?, [Task<Void, Never>]) {
        lock.lock()
        let precheckTask = precheck
        let muxTasks = Array(muxes.values)
        lock.unlock()
        return (precheckTask, muxTasks)
    }
}

/// The Cancel flag. Set from the main thread, read by the runner's task.
private final class StopFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false
    private var immediate = false

    var isSet: Bool {
        lock.lock()
        defer { lock.unlock() }
        return value
    }

    var isImmediate: Bool {
        lock.lock()
        defer { lock.unlock() }
        return immediate
    }

    func set() {
        lock.lock()
        value = true
        lock.unlock()
    }

    /// Also requests a stop, and marks the interrupted row Ready instead of cancelled.
    func setImmediate() {
        lock.lock()
        value = true
        immediate = true
        lock.unlock()
    }

    func clear() {
        lock.lock()
        value = false
        immediate = false
        lock.unlock()
    }
}
