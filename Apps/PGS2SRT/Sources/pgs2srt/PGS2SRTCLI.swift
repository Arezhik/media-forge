import Foundation
import PGSCore

#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

#if os(macOS)
import MediaCore
import VisionOCR
#endif

@main
struct PGS2SRTCLI {
    static func main() async {
        do {
            switch try ConversionCommand.parse(CommandLine.arguments) {
            case .help:
                print(ConversionCommand.helpText)
            case let .convert(command):
                let code = await convert(command)
                if code != 0 {
                    exit(code)
                }
            }
        } catch {
            let message = "pgs2srt: \(error.localizedDescription)\n\n\(ConversionCommand.helpText)\n"
            FileHandle.standardError.write(Data(message.utf8))
            exit(2)
        }
    }

    static func convert(_ command: ConversionCommand) async -> Int32 {
        #if os(macOS)
        return await convertOnMac(command)
        #else
        let message = "pgs2srt: text recognition uses Apple Vision and only runs on macOS.\n"
        FileHandle.standardError.write(Data(message.utf8))
        return 1
        #endif
    }
}

#if os(macOS)
private struct CLIFileOutcome: Sendable {
    var code: Int32
    var cues: Int
    var benchmark: String
}

private func convertOnMac(_ command: ConversionCommand) async -> Int32 {
    let cores = MachineCoreProbe.performanceCores()
    let plan = command.resolvedPlan(probedCores: cores)
    let route = command.effectiveRoute(plan: plan)
    if plan.ignoresMetal && (command.compute != .automatic || command.handoff != .cgimage) {
        let line = "Metal GPU ignored because --parallel-cues or --parallel-files is set\n"
        FileHandle.standardError.write(Data(line.utf8))
        DebugLog.shared.record(.ocr, "Metal GPU ignored because a parallel flag is on")
    }
    let watch = PerformanceWatch()
    watch.start(
        probe: PerformanceProbes.live(),
        parallelCues: command.parallelCues != nil,
        parallelFiles: command.parallelFiles != nil,
        cueWorkers: plan.cueWorkers,
        fileWorkers: plan.fileWorkers,
        inFlightCap: plan.inFlightCap
    )
    let started = Date()
    let inputs = command.inputs
    let limit = max(1, plan.fileWorkers)
    var outcomes: [CLIFileOutcome?] = Array(repeating: nil, count: inputs.count)
    await withTaskGroup(of: (Int, CLIFileOutcome).self) { group in
        var next = 0
        var running = 0
        func schedule() {
            while running < limit && next < inputs.count {
                let index = next
                let input = inputs[index]
                next += 1
                running += 1
                group.addTask {
                    let outcome = await convertOne(
                        command: command,
                        plan: plan,
                        route: route,
                        input: input,
                        watch: watch
                    )
                    return (index, outcome)
                }
            }
        }
        schedule()
        while let (index, outcome) = await group.next() {
            running -= 1
            outcomes[index] = outcome
            schedule()
        }
    }
    let wall = Date().timeIntervalSince(started)
    let summary = watch.stop()
    var totalCues = 0
    var failed = false
    for outcome in outcomes {
        guard let outcome else { continue }
        totalCues += outcome.cues
        if outcome.code != 0 { failed = true }
        if command.benchmark && !outcome.benchmark.isEmpty {
            FileHandle.standardOutput.write(Data(outcome.benchmark.utf8))
            DebugLog.shared.record(.ocr, outcome.benchmark)
        }
    }
    var text = ""
    if !command.benchmark {
        text += "cue workers \(plan.cueWorkers)\n"
        text += "file workers \(plan.fileWorkers)\n"
        text += "cues \(totalCues)\n"
        text += "wall \(ConversionPerformanceSummary.seconds(wall, digits: 2))\n"
    }
    text += summary.rendered()
    FileHandle.standardOutput.write(Data(text.utf8))
    DebugLog.shared.record(.ocr, text)
    return failed ? 1 : 0
}

private func convertOne(
    command: ConversionCommand,
    plan: ParallelWorkPlan,
    route: OCRRequestRoute,
    input: ConversionCommandInput,
    watch: PerformanceWatch
) async -> CLIFileOutcome {
    let fileStarted = Date()
    var cueCount = 0
    defer {
        watch.noteFile(wallSeconds: Date().timeIntervalSince(fileStarted), cueCount: cueCount)
    }
    do {
        let data = try Data(contentsOf: URL(fileURLWithPath: input.inputPath))
        let pipeline = TranscriptionPipeline(
            languages: command.languages,
            maxConcurrent: plan.cueWorkers,
            italics: command.italics,
            onCueTiming: { seconds in
                watch.noteCue(seconds)
            }
        )
        let log = StandardError()
        let recognizer = VisionOCR(
            retryIfNoText: command.retryIfNoText,
            route: route.compute,
            handoff: route.handoff,
            benchmark: command.benchmark
        )
        let result = try await pipeline.transcribeFile(data: data, recognizer: recognizer) { progress in
            log.write("\(progress.completed)/\(progress.total)\n")
        }
        cueCount = result.cues.count
        var benchmark = ""
        if command.benchmark {
            let report = OCRBenchmarkReport(
                cues: recognizer.benchmarkSnapshot(),
                peakRSSBytes: ProcessResidentMemory.peakBytes(),
                chip: VisionOCR.chipName
            )
            benchmark = report.rendered()
        }
        try result.srt.write(to: URL(fileURLWithPath: input.outputPath), atomically: true, encoding: .utf8)
        var summary = "Wrote \(input.outputPath)\nCues: \(result.cues.count)\nUnrecognized: \(result.failures.count)\n"
        for failure in result.failures {
            summary += "  \(failure.description)\n"
        }
        FileHandle.standardError.write(Data(summary.utf8))
        return CLIFileOutcome(code: 0, cues: result.cues.count, benchmark: benchmark)
    } catch {
        let message = "pgs2srt: \(error.localizedDescription)\n"
        FileHandle.standardError.write(Data(message.utf8))
        return CLIFileOutcome(code: 1, cues: cueCount, benchmark: "")
    }
}

private final class StandardError: @unchecked Sendable {
    func write(_ text: String) {
        FileHandle.standardError.write(Data(text.utf8))
    }
}
#endif
