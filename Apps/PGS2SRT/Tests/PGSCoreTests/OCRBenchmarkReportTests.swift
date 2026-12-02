import XCTest
import PGSCore

final class OCRBenchmarkReportTests: XCTestCase {
    func testSummaryDropsTheFirstTwoCuesFromTheMedianOnly() {
        let cues = [
            timing(1, vision: 10_000_000),
            timing(2, vision: 20_000_000),
            timing(3, vision: 40_000_000),
            timing(4, vision: 30_000_000),
            timing(5, vision: 50_000_000)
        ]
        let report = OCRBenchmarkReport(cues: cues, peakRSSBytes: 4096, chip: "Apple M2")
        XCTAssertEqual(report.keptCues.map(\.index), [3, 4, 5])
        XCTAssertEqual(report.medianVisionNanoseconds, 40_000_000)
        let text = report.rendered()
        XCTAssertTrue(text.hasPrefix("cue 1 prepare=1.000ms handoff=2.000ms vision=10.000ms extract=0.500ms\n"))
        XCTAssertTrue(text.contains("cue 2 prepare=1.000ms"))
        XCTAssertTrue(text.contains("cue 5 prepare=1.000ms"))
        XCTAssertTrue(text.contains("summary cues=5 medianVision=40.000ms peakRSS=4096\n"))
        XCTAssertTrue(text.hasSuffix("chip Apple M2\n"))
        XCTAssertFalse(text.contains("Hello"))
    }

    func testEvenMedianAndWarmupShorterThanTwoCues() {
        let pair = OCRBenchmarkReport(
            cues: [timing(1, vision: 10_000_000), timing(2, vision: 80_000_000)],
            peakRSSBytes: 0,
            chip: " "
        )
        XCTAssertTrue(pair.keptCues.isEmpty)
        XCTAssertNil(pair.medianVisionNanoseconds)
        XCTAssertTrue(pair.rendered().contains("summary cues=2 medianVision=n/a peakRSS=0\nchip unavailable\n"))

        let even = OCRBenchmarkReport(
            cues: [
                timing(1, vision: 1),
                timing(2, vision: 1),
                timing(3, vision: 10_000_000),
                timing(4, vision: 20_000_000)
            ],
            peakRSSBytes: 8,
            chip: "Intel"
        )
        XCTAssertEqual(even.medianVisionNanoseconds, 15_000_000)
        XCTAssertTrue(even.rendered().contains("medianVision=15.000ms"))
    }

    func testCollectorNumbersCuesInRecordOrder() {
        let collector = OCRBenchmarkCollector()
        collector.record(prepareNanoseconds: 1, handoffNanoseconds: 2, visionNanoseconds: 3, extractNanoseconds: 4)
        collector.record(prepareNanoseconds: 5, handoffNanoseconds: 6, visionNanoseconds: 7, extractNanoseconds: 8)
        let cues = collector.snapshot()
        XCTAssertEqual(cues.map(\.index), [1, 2])
        XCTAssertEqual(cues[1].visionNanoseconds, 7)
    }

    func testPeakResidentBytesIsReadable() {
        XCTAssertGreaterThan(ProcessResidentMemory.peakBytes(), 0)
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
