import XCTest
import PGSCore

final class ParallelWorkPlanTests: XCTestCase {
    func testBothFlagsOffKeepsRecognitionConcurrencyAndHonorsMetal() {
        let plan = ParallelWorkPlan.resolve(request(cues: false, files: false, recognition: 4, cores: 16))
        XCTAssertEqual(plan.cueWorkers, 4)
        XCTAssertEqual(plan.fileWorkers, 1)
        XCTAssertFalse(plan.ignoresMetal)
        XCTAssertEqual(plan.inFlightPasses, 4)
    }

    func testParallelCuesAutoScalesWithPerformanceCores() {
        XCTAssertEqual(cues(cores: 4), 4)
        XCTAssertEqual(cues(cores: 6), 5)
        XCTAssertEqual(cues(cores: 8), 6)
        XCTAssertEqual(cues(cores: 16), 6)
        XCTAssertEqual(ParallelWorkPlan.autoCueWorkers(probedCores: 0), 4)
    }

    func testAutoLabelsNameTheWorkerCountForThisMac() {
        XCTAssertEqual(ParallelWorkPlan.autoCueWorkersLabel(probedCores: 4), "Auto (4 on this Mac)")
        XCTAssertEqual(ParallelWorkPlan.autoCueWorkersLabel(probedCores: 6), "Auto (5 on this Mac)")
        XCTAssertEqual(ParallelWorkPlan.autoCueWorkersLabel(probedCores: 16), "Auto (6 on this Mac)")

        // Four cores stay at two file workers, so Parallel cues does not add a cap note.
        XCTAssertEqual(
            ParallelWorkPlan.autoFileWorkersLabel(probedCores: 4, parallelCues: true),
            "Auto (2 on this Mac)"
        )
        XCTAssertEqual(
            ParallelWorkPlan.autoFileWorkersLabel(probedCores: 8, parallelCues: false),
            "Auto (2 on this Mac)"
        )
        // Sixteen cores would pick four file workers. With Parallel cues on, the cap lowers that to two.
        XCTAssertEqual(
            ParallelWorkPlan.autoFileWorkersLabel(probedCores: 16, parallelCues: false),
            "Auto (4 on this Mac)"
        )
        XCTAssertEqual(
            ParallelWorkPlan.autoFileWorkersLabel(probedCores: 16, parallelCues: true),
            "Auto (4 on this Mac) (capped to 2 with Parallel cues on)"
        )
        XCTAssertEqual(
            ParallelWorkPlan.autoFileWorkersLabel(probedCores: 10, parallelCues: true),
            "Auto (3 on this Mac) (capped to 2 with Parallel cues on)"
        )
    }

    func testParallelFilesAutoScalesWithPerformanceCores() {
        XCTAssertEqual(files(cores: 4), 2)
        XCTAssertEqual(files(cores: 8), 2)
        XCTAssertEqual(files(cores: 10), 3)
        XCTAssertEqual(files(cores: 12), 3)
        XCTAssertEqual(files(cores: 16), 4)
        XCTAssertEqual(ParallelWorkPlan.autoFileWorkers(probedCores: 13), 4)
    }

    func testBothOnAtFourCoresStaysUnderTheCap() {
        let plan = ParallelWorkPlan.resolve(
            request(cues: true, files: true, recognition: 4, cores: 4)
        )
        XCTAssertEqual(plan.fileWorkers, 2)
        XCTAssertEqual(plan.cueWorkers, 4)
        XCTAssertEqual(plan.inFlightCap, 8)
        XCTAssertEqual(plan.inFlightPasses, 8)
        XCTAssertTrue(plan.ignoresMetal)
    }

    func testBothOnAtSixteenCoresLowersFileWorkersFirst() {
        let plan = ParallelWorkPlan.resolve(
            request(cues: true, files: true, recognition: 4, cores: 16)
        )
        XCTAssertEqual(plan.inFlightCap, 12)
        XCTAssertEqual(plan.fileWorkers, 2)
        XCTAssertEqual(plan.cueWorkers, 6)
        XCTAssertEqual(plan.inFlightPasses, 12)
    }

    func testParallelFilesOnWithRecognitionStepperIsCapped() {
        let plan = ParallelWorkPlan.resolve(
            request(cues: false, files: true, recognition: 8, cores: 8)
        )
        XCTAssertEqual(plan.inFlightCap, 8)
        XCTAssertEqual(plan.fileWorkers, 2)
        XCTAssertEqual(plan.cueWorkers, 4)
        XCTAssertEqual(plan.inFlightPasses, 8)
        XCTAssertTrue(plan.ignoresMetal)
    }

    func testManualCountsAndBenchmarkStayInsideTheirClamps() {
        var manual = request(cues: true, files: true, recognition: 4, cores: 8)
        manual.cuesMode = .manual
        manual.cuesManualCount = 3
        manual.filesMode = .manual
        manual.filesManualCount = 3
        manual.cuesManualCount = 2
        manual.filesManualCount = 2
        let plan = ParallelWorkPlan.resolve(manual)
        XCTAssertEqual(plan.cueWorkers, 2)
        XCTAssertEqual(plan.fileWorkers, 2)
        XCTAssertEqual(plan.inFlightPasses, 4)

        var wide = request(cues: true, files: false, recognition: 4, cores: 8)
        wide.cuesMode = .manual
        wide.cuesManualCount = 100
        XCTAssertEqual(ParallelWorkPlan.resolve(wide).cueWorkers, 32)

        var manyFiles = request(cues: false, files: true, recognition: 1, cores: 8)
        manyFiles.filesMode = .manual
        manyFiles.filesManualCount = 9
        let clampedFiles = ParallelWorkPlan.resolve(manyFiles)
        XCTAssertEqual(clampedFiles.fileWorkers, 4)
        XCTAssertEqual(clampedFiles.cueWorkers, 1)

        manual.forcesSerial = true
        let serial = ParallelWorkPlan.resolve(manual)
        XCTAssertEqual(serial.cueWorkers, 1)
        XCTAssertEqual(serial.fileWorkers, 1)
        XCTAssertTrue(serial.ignoresMetal)
    }

    func testMissingParallelKeysStayOffAndAuto() {
        let suite = "pgs2srt.tests.parallel.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        XCTAssertEqual(ConversionPreferenceKey.parallelCues, "experimental.parallelCues")
        XCTAssertEqual(ConversionPreferenceKey.parallelCuesMode, "experimental.parallelCuesMode")
        XCTAssertEqual(ConversionPreferenceKey.parallelCuesCount, "experimental.parallelCuesCount")
        XCTAssertEqual(ConversionPreferenceKey.parallelFiles, "experimental.parallelFiles")
        XCTAssertEqual(ConversionPreferenceKey.parallelFilesMode, "experimental.parallelFilesMode")
        XCTAssertEqual(ConversionPreferenceKey.parallelFilesCount, "experimental.parallelFilesCount")
        let loaded = ConversionPreferenceStore.load(from: defaults)
        XCTAssertFalse(loaded.parallelCues)
        XCTAssertEqual(loaded.parallelCuesMode, .auto)
        XCTAssertEqual(loaded.parallelCuesCount, ConversionPreferences.defaultParallelCuesCount)
        XCTAssertFalse(loaded.parallelFiles)
        XCTAssertEqual(loaded.parallelFilesMode, .auto)
        XCTAssertEqual(loaded.parallelFilesCount, ConversionPreferences.defaultParallelFilesCount)
        XCTAssertEqual(loaded.ocrRequest, .automatic)

        var on = loaded
        on.experimentalMetalGPU = true
        on.parallelCues = true
        on.parallelCuesMode = .manual
        on.parallelCuesCount = 99
        on.parallelFiles = true
        on.parallelFilesMode = .manual
        on.parallelFilesCount = 0
        ConversionPreferenceStore.save(on, to: defaults)
        let stored = ConversionPreferenceStore.load(from: defaults)
        XCTAssertTrue(stored.parallelCues)
        XCTAssertEqual(stored.parallelCuesMode, .manual)
        XCTAssertEqual(stored.parallelCuesCount, 8)
        XCTAssertTrue(stored.parallelFiles)
        XCTAssertEqual(stored.parallelFilesMode, .manual)
        XCTAssertEqual(stored.parallelFilesCount, 2)
        XCTAssertEqual(stored.ocrRequest, .automatic)
        XCTAssertTrue(stored.logDescription.contains("parallel cues manual 8"))
        XCTAssertTrue(stored.logDescription.contains("parallel files manual 2"))
    }

    private func cues(cores: Int) -> Int {
        ParallelWorkPlan.resolve(request(cues: true, files: false, recognition: 4, cores: cores)).cueWorkers
    }

    private func files(cores: Int) -> Int {
        // Recognition 1 keeps the product under the in-flight cap, so this checks the Auto formula.
        ParallelWorkPlan.resolve(request(cues: false, files: true, recognition: 1, cores: cores)).fileWorkers
    }

    private func request(cues: Bool, files: Bool, recognition: Int, cores: Int) -> ParallelWorkRequest {
        ParallelWorkRequest(
            parallelCues: cues,
            parallelFiles: files,
            recognitionConcurrency: recognition,
            probedCores: cores
        )
    }
}
