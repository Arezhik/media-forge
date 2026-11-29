import MediaCore
import XCTest
@testable import MP4SubRipCore

final class ExtractionModeTests: XCTestCase {
    func testMissingOrUnknownDefaultsStayOneAtATime() {
        let defaults = makeDefaults()
        XCTAssertEqual(ExtractionMode.load(defaults), .oneAtATime)
        XCTAssertEqual(ExtractionMode.oneAtATime.title, "One at a Time")
        XCTAssertEqual(ExtractionMode.parallel.title, "Parallel")
        defaults.set("sideways", forKey: ExtractionMode.defaultsKey)
        XCTAssertEqual(ExtractionMode.load(defaults), .oneAtATime)
    }

    func testModeRoundTripsThroughDefaults() {
        let defaults = makeDefaults()
        ExtractionMode.parallel.save(to: defaults)
        XCTAssertEqual(defaults.string(forKey: ExtractionMode.defaultsKey), ExtractionMode.parallel.rawValue)
        XCTAssertEqual(ExtractionMode.load(defaults), .parallel)
        ExtractionMode.oneAtATime.save(to: defaults)
        XCTAssertEqual(ExtractionMode.load(defaults), .oneAtATime)
    }

    func testSlotCountIsOneOrTheParallelLimit() {
        XCTAssertEqual(ExtractionMode.oneAtATime.slotCount(activeProcessorCount: 8), 1)
        XCTAssertEqual(ExtractionMode.oneAtATime.slotCount(activeProcessorCount: 2), 1)
        XCTAssertEqual(ExtractionMode.parallel.slotCount(activeProcessorCount: 8), 4)
        XCTAssertEqual(ExtractionMode.parallel.slotCount(activeProcessorCount: 2), 2)
    }

    func testStoredConcurrencyOverridesTheProcessorDefault() {
        XCTAssertEqual(ExtractionMode.parallel.slotCount(activeProcessorCount: 16, concurrency: 3), 3)
        XCTAssertEqual(ExtractionMode.parallel.slotCount(activeProcessorCount: 2, concurrency: 1), 2)
        XCTAssertEqual(ExtractionMode.parallel.slotCount(activeProcessorCount: 2, concurrency: 99), 8)
        XCTAssertEqual(ExtractionMode.oneAtATime.slotCount(activeProcessorCount: 16, concurrency: 8), 1)
        XCTAssertEqual(ParallelConcurrency.admitted(pending: 6, mode: .parallel, concurrency: 3), 3)
        XCTAssertEqual(ParallelConcurrency.admitted(pending: 2, mode: .parallel, concurrency: 3), 2)
        XCTAssertEqual(ParallelConcurrency.admitted(pending: 6, mode: .oneAtATime, concurrency: 3), 1)
        XCTAssertEqual(ParallelConcurrency.admitted(pending: 0, mode: .parallel, concurrency: 3), 0)
    }

    func testParallelConcurrencyRoundTripsAndClamps() {
        let defaults = makeDefaults()
        XCTAssertEqual(ParallelConcurrency.load(defaults, activeProcessorCount: 8), 4)
        XCTAssertEqual(ParallelConcurrency.load(defaults, activeProcessorCount: 2), 2)
        XCTAssertFalse(LanguageCodeNaming.load(defaults))
        ParallelConcurrency.save(3, to: defaults)
        LanguageCodeNaming.save(true, to: defaults)
        XCTAssertEqual(ParallelConcurrency.load(defaults, activeProcessorCount: 16), 3)
        XCTAssertTrue(LanguageCodeNaming.load(defaults))
        ParallelConcurrency.save(1, to: defaults)
        XCTAssertEqual(defaults.integer(forKey: ParallelConcurrency.defaultsKey), 2)
        ParallelConcurrency.save(99, to: defaults)
        XCTAssertEqual(defaults.integer(forKey: ParallelConcurrency.defaultsKey), 8)
        LanguageCodeNaming.save(false, to: defaults)
        XCTAssertFalse(LanguageCodeNaming.load(defaults))
    }

    func testDebugLogHeaderShowsTheStoredExtractionSettings() {
        let on = ExtractionSettingsLine.fragment(concurrency: 3, alwaysIncludeLanguageCode: true)
        XCTAssertEqual(on, "concurrency 3, always include language code on")
        let off = ExtractionSettingsLine.fragment(concurrency: 1, alwaysIncludeLanguageCode: false)
        XCTAssertEqual(off, "concurrency 2, always include language code off")
        let header = DebugLogDocument.header(
            appName: "MP4SubRip",
            for: DebugEnvironment(
                appVersion: "1.1.0",
                appBuild: "17",
                operatingSystem: "macOS 15",
                model: "Mac",
                chip: "Apple silicon",
                architecture: "arm64",
                runningUnderRosetta: false,
                settings: "mode Parallel, \(on)"
            )
        )
        XCTAssertTrue(header.contains("Settings: mode Parallel, concurrency 3, always include language code on"))
        XCTAssertFalse(header.contains("always include language code off"))
    }

    func testParallelLimitFloorsAtTwoAndCapsAtFour() {
        XCTAssertEqual(ParallelLimit.default(activeProcessorCount: -4), 2)
        XCTAssertEqual(ParallelLimit.default(activeProcessorCount: 0), 2)
        XCTAssertEqual(ParallelLimit.default(activeProcessorCount: 1), 2)
        XCTAssertEqual(ParallelLimit.default(activeProcessorCount: 2), 2)
        XCTAssertEqual(ParallelLimit.default(activeProcessorCount: 3), 2)
        XCTAssertEqual(ParallelLimit.default(activeProcessorCount: 4), 2)
        XCTAssertEqual(ParallelLimit.default(activeProcessorCount: 7), 3)
        XCTAssertEqual(ParallelLimit.default(activeProcessorCount: 8), 4)
        XCTAssertEqual(ParallelLimit.default(activeProcessorCount: 16), 4)
    }

    private func makeDefaults() -> UserDefaults {
        let name = "ExtractionModeTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }
}
