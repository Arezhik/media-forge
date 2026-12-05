import XCTest
import PGSCore

final class ConversionPerformanceSummaryTests: XCTestCase {
    func testRenderedSummaryUsesInjectedValuesAndNamesThermalState() {
        let summary = ConversionPerformanceSummary(
            machine: PerformanceMachineFacts(
                model: "Mac14,6",
                machine: "arm64",
                performanceCores: 8,
                efficiencyCores: nil,
                physicalMemoryBytes: 17_179_869_184
            ),
            parallelCues: true,
            parallelFiles: false,
            cueWorkers: 6,
            fileWorkers: 1,
            inFlightCap: 8,
            files: [
                FilePerformanceTiming(wallSeconds: 1.2, cueCount: 4, cueOCRSeconds: [0.1, 0.2, 0.4, 0.8])
            ],
            sampleCount: 3,
            peakFootprintBytes: 4096,
            cpuUserSeconds: 1.5,
            cpuSystemSeconds: 0.25,
            thermalStart: .nominal,
            thermalEnd: .fair,
            seriousSeconds: 0,
            criticalSeconds: 1.5,
            lowPowerStart: false,
            lowPowerEnd: true
        )
        let text = summary.rendered()
        XCTAssertTrue(text.contains("performance summary"))
        XCTAssertTrue(text.contains("model Mac14,6 machine arm64"))
        XCTAssertTrue(text.contains("performance cores 8 efficiency cores unavailable"))
        XCTAssertTrue(text.contains("physical memory 17179869184"))
        XCTAssertTrue(text.contains("parallel cues on parallel files off"))
        XCTAssertTrue(text.contains("plan cue workers 6 file workers 1 cap 8"))
        XCTAssertTrue(text.contains("file 1 wall 1.20s cues 4"))
        XCTAssertTrue(text.contains("cue ocr median 0.300s p95 0.800s"))
        XCTAssertTrue(text.contains("samples 3 peak phys_footprint 4096"))
        XCTAssertTrue(text.contains("cpu user 1.50s system 0.25s"))
        XCTAssertTrue(text.contains("thermal state, not temperature start nominal end fair"))
        XCTAssertTrue(text.contains("thermal serious 0.00s critical 1.50s"))
        XCTAssertTrue(text.contains("low power start off end on"))
        XCTAssertFalse(text.contains("Hello"))
        XCTAssertFalse(text.localizedCaseInsensitiveContains("temperature sensor"))
    }

    func testRecorderBuildsMedianPeakAndThermalDurationsFromInjectedSamples() {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let recorder = ConversionPerformanceRecorder()
        recorder.begin(
            at: start,
            sample: PerformanceProbeSample(
                footprintBytes: 100,
                cpuUserSeconds: 1,
                cpuSystemSeconds: 0.5,
                thermal: .nominal,
                lowPower: false
            ),
            machine: PerformanceMachineFacts(
                model: "Mac",
                machine: "arm64",
                performanceCores: 4,
                efficiencyCores: 4,
                physicalMemoryBytes: 8
            ),
            parallelCues: false,
            parallelFiles: false,
            cueWorkers: 4,
            fileWorkers: 1,
            inFlightCap: 8
        )
        recorder.noteCue(0.2)
        recorder.noteCue(0.1)
        recorder.noteCue(0.3)
        recorder.noteFile(wallSeconds: 2, cueCount: 3)
        recorder.noteThermal(.serious, at: start.addingTimeInterval(10))
        recorder.noteThermal(.critical, at: start.addingTimeInterval(15))
        recorder.noteLowPower(true)
        let summary = recorder.finish(
            final: PerformanceProbeSample(
                footprintBytes: 250,
                cpuUserSeconds: 2,
                cpuSystemSeconds: 1,
                thermal: .critical,
                lowPower: true
            ),
            at: start.addingTimeInterval(20)
        )
        XCTAssertEqual(summary.sampleCount, 2)
        XCTAssertEqual(summary.peakFootprintBytes, 250)
        XCTAssertEqual(summary.cpuUserSeconds, 1, accuracy: 0.0001)
        XCTAssertEqual(summary.cpuSystemSeconds, 0.5, accuracy: 0.0001)
        XCTAssertEqual(summary.thermalStart, .nominal)
        XCTAssertEqual(summary.thermalEnd, .critical)
        XCTAssertEqual(summary.seriousSeconds, 5, accuracy: 0.0001)
        XCTAssertEqual(summary.criticalSeconds, 5, accuracy: 0.0001)
        XCTAssertFalse(summary.lowPowerStart)
        XCTAssertTrue(summary.lowPowerEnd)
        XCTAssertEqual(summary.files.count, 1)
        XCTAssertEqual(ConversionPerformanceSummary.median(summary.files[0].cueOCRSeconds) ?? -1, 0.2, accuracy: 0.0001)
        XCTAssertEqual(summary.files[0].cueCount, 3)
        XCTAssertFalse(summary.rendered().contains("subtitle"))
    }

    func testSamplerRecordsTheOpeningSampleAndLaterSamplesUntilStop() async {
        let probe = CountingProbe()
        let watch = PerformanceWatch()
        watch.start(
            probe: probe.hooks,
            interval: 0.02,
            parallelCues: false,
            parallelFiles: true,
            cueWorkers: 4,
            fileWorkers: 2,
            inFlightCap: 8
        )
        let sawThree = await probe.waitUntil(3, timeout: 1)
        watch.noteCue(0.05)
        watch.noteFile(wallSeconds: 0.4, cueCount: 1)
        let summary = watch.stop()
        XCTAssertTrue(sawThree)
        XCTAssertGreaterThanOrEqual(summary.sampleCount, 3)
        XCTAssertEqual(summary.fileWorkers, 2)
        XCTAssertEqual(summary.files.first?.cueCount, 1)
        XCTAssertFalse(watch.isRunning)
        let again = watch.stop()
        XCTAssertEqual(again.sampleCount, summary.sampleCount)
    }
}

private final class CountingProbe: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0

    var hooks: PerformanceProbeHooks {
        PerformanceProbeHooks(
            sample: { self.note() },
            facts: {
                PerformanceMachineFacts(
                    model: "test",
                    machine: "test",
                    performanceCores: 4,
                    efficiencyCores: nil,
                    physicalMemoryBytes: 1
                )
            }
        )
    }

    func waitUntil(_ target: Int, timeout: TimeInterval) async -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if current() >= target { return true }
            try? await Task.sleep(nanoseconds: 5_000_000)
        }
        return current() >= target
    }

    private func note() -> PerformanceProbeSample {
        lock.lock()
        count += 1
        lock.unlock()
        return PerformanceProbeSample(
            footprintBytes: UInt64(count),
            cpuUserSeconds: Double(count),
            cpuSystemSeconds: 0,
            thermal: .nominal,
            lowPower: false
        )
    }

    private func current() -> Int {
        lock.lock()
        defer { lock.unlock() }
        return count
    }
}
