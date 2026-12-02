import XCTest
@testable import PGSCore

final class BenchmarkKitTests: XCTestCase {
    func testFourArmsMatchTheShareableScriptOrder() throws {
        let arguments = BenchmarkKit.arms.map { $0.arguments.joined(separator: " ") }
        XCTAssertEqual(arguments, [
            "--compute automatic --handoff cgimage --benchmark",
            "--compute metal-main --handoff cgimage --benchmark",
            "--compute metal-all --handoff cgimage --benchmark",
            "--compute metal-all --handoff ciimage --benchmark",
        ])

        let script = try String(contentsOf: benchmarkScriptURL(), encoding: .utf8)
        var remainder = script[...]
        for arm in BenchmarkKit.arms {
            let call = "run_arm \(arm.compute.rawValue) \(arm.handoff.rawValue)"
            guard let range = remainder.range(of: call) else {
                return XCTFail("missing \(call)")
            }
            remainder = remainder[range.upperBound...]
        }
        XCTAssertTrue(script.contains("set -euo pipefail"))
        XCTAssertTrue(script.contains("sysctl -n machdep.cpu.brand_string"))
        XCTAssertTrue(script.contains("sw_vers"))
        XCTAssertTrue(script.contains("results.txt"))
        XCTAssertTrue(script.contains("^(summary |chip )"))
        XCTAssertFalse(script.contains("swift run"))
    }

    func testSummaryLinesOmitCueLinesAndSubtitleText() {
        let cues = [
            timing(1, vision: 10_000_000),
            timing(2, vision: 20_000_000),
            timing(3, vision: 40_000_000),
            timing(4, vision: 30_000_000),
            timing(5, vision: 50_000_000),
        ]
        let report = OCRBenchmarkReport(cues: cues, peakRSSBytes: 4096, chip: "Apple M2")
        let output = report.rendered() + "Hello from the picture\n"
        XCTAssertEqual(
            BenchmarkKit.summaryLines(from: output),
            [
                "summary cues=5 medianVision=40.000ms peakRSS=4096",
                "chip Apple M2",
            ]
        )
        let joined = BenchmarkKit.summaryLines(from: output).joined(separator: "\n")
        XCTAssertFalse(joined.contains("cue "))
        XCTAssertFalse(joined.contains("Hello"))
    }

    private func benchmarkScriptURL() -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("scripts/benchmark/run-benchmark.sh")
    }

    private func timing(_ index: Int, vision: Int64) -> OCRCueTiming {
        OCRCueTiming(
            index: index,
            prepareNanoseconds: 1_000_000,
            handoffNanoseconds: 2_000_000,
            visionNanoseconds: vision,
            extractNanoseconds: 500_000
        )
    }
}
