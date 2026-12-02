import Foundation

/// One serial arm of the shareable CLI benchmark kit.
/// Order matches `scripts/benchmark/run-benchmark.sh`.
struct BenchmarkKitArm: Equatable, Sendable {
    var compute: OCRComputeRoute
    var handoff: OCRHandoff

    init(compute: OCRComputeRoute, handoff: OCRHandoff) {
        self.compute = compute
        self.handoff = handoff
    }

    /// Flags for the `pgs2srt` binary that ships beside the kit script.
    var arguments: [String] {
        ["--compute", compute.rawValue, "--handoff", handoff.rawValue, "--benchmark"]
    }
}

/// The four arms a friend runs, in order, after unzipping `pgs2srt-cli-benchmark`.
enum BenchmarkKit {
    static let arms: [BenchmarkKitArm] = [
        BenchmarkKitArm(compute: .automatic, handoff: .cgimage),
        BenchmarkKitArm(compute: .metalMain, handoff: .cgimage),
        BenchmarkKitArm(compute: .metalAll, handoff: .cgimage),
        BenchmarkKitArm(compute: .metalAll, handoff: .ciimage),
    ]

    /// Summary and chip lines only. Cue lines and subtitle text stay out of `results.txt`.
    static func summaryLines(from output: String) -> [String] {
        output.split(whereSeparator: \.isNewline).compactMap { line in
            let text = String(line)
            if text.hasPrefix("summary ") || text.hasPrefix("chip ") {
                return text
            }
            return nil
        }
    }
}
