import XCTest
import PGSCore

final class OCRComputeRouteTests: XCTestCase {
    func testMetalMainPinsOnlyTheMainStage() {
        let stages: [OCRComputeStageID: [OCRComputeDeviceKind]] = [
            .main: [.cpu, .gpu],
            .postProcessing: [.gpu],
            .other("extra"): [.cpu]
        ]
        let plan = OCRComputePlanner.plan(route: .metalMain, stages: stages)
        XCTAssertEqual(plan.pinnedStages, [.main])
        XCTAssertTrue(plan.pinsGPU)
        XCTAssertFalse(plan.usesAutomaticRequest)
        XCTAssertNil(plan.logMessage)
        XCTAssertFalse(plan.pinnedStages.contains(.postProcessing))
    }

    func testMetalAllPinsEveryStageThatHasAGPU() {
        let stages: [OCRComputeStageID: [OCRComputeDeviceKind]] = [
            .postProcessing: [.neuralEngine],
            .other("extra"): [.gpu],
            .main: [.gpu, .cpu]
        ]
        let plan = OCRComputePlanner.plan(route: .metalAll, stages: stages)
        XCTAssertEqual(plan.pinnedStages, [.main, .other("extra")])
        XCTAssertTrue(plan.pinsGPU)
        XCTAssertNil(plan.logMessage)
    }

    func testMetalRoutesWithoutAGPUFallBackToAutomatic() {
        let stages: [OCRComputeStageID: [OCRComputeDeviceKind]] = [
            .main: [.cpu],
            .postProcessing: [.neuralEngine, .other]
        ]
        for route in [OCRComputeRoute.metalMain, .metalAll] {
            let plan = OCRComputePlanner.plan(route: route, stages: stages)
            XCTAssertTrue(plan.pinnedStages.isEmpty, route.rawValue)
            XCTAssertFalse(plan.pinsGPU, route.rawValue)
            XCTAssertTrue(plan.usesAutomaticRequest, route.rawValue)
            XCTAssertEqual(plan.logMessage, OCRComputePlan.metalGPUUnavailable, route.rawValue)
        }
    }

    func testMetalMainDoesNotPinAnotherStageWhenMainHasNoGPU() {
        let stages: [OCRComputeStageID: [OCRComputeDeviceKind]] = [
            .postProcessing: [.gpu]
        ]
        let plan = OCRComputePlanner.plan(route: .metalMain, stages: stages)
        XCTAssertTrue(plan.usesAutomaticRequest)
        XCTAssertEqual(plan.logMessage, OCRComputePlan.metalGPUUnavailable)

        let all = OCRComputePlanner.plan(route: .metalAll, stages: stages)
        XCTAssertEqual(all.pinnedStages, [.postProcessing])
        XCTAssertNil(all.logMessage)
    }

    func testAutomaticRouteDoesNotPin() {
        let stages: [OCRComputeStageID: [OCRComputeDeviceKind]] = [
            .main: [.gpu]
        ]
        let plan = OCRComputePlanner.plan(route: .automatic, stages: stages)
        XCTAssertEqual(plan, .automatic)
    }

    func testCIImageFallsBackWhenMetalIsMissing() {
        XCTAssertEqual(OCRHandoffPlanner.resolve(requested: .cgimage, metalAvailable: false), .cgimage)
        XCTAssertEqual(OCRHandoffPlanner.resolve(requested: .ciimage, metalAvailable: true), .ciimage)
        XCTAssertEqual(
            OCRHandoffPlanner.resolve(requested: .ciimage, metalAvailable: false),
            .cgimageBecauseMetalUnavailable
        )
        XCTAssertEqual(OCRComputePlan.metalHandoffUnavailable, "Metal handoff unavailable")
    }

    func testMissingMetalGPUKeyStaysOff() {
        let suite = "pgs2srt.tests.metal.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        XCTAssertEqual(ConversionPreferenceKey.metalGPU, "experimental.metalGPU")
        XCTAssertNil(defaults.object(forKey: ConversionPreferenceKey.metalGPU))
        let loaded = ConversionPreferenceStore.load(from: defaults)
        XCTAssertFalse(loaded.experimentalMetalGPU)
        XCTAssertEqual(loaded.ocrRequest, .automatic)
        XCTAssertEqual(loaded.ocrRequest.compute, .automatic)
        XCTAssertEqual(loaded.ocrRequest.handoff, .cgimage)
        XCTAssertNil(defaults.object(forKey: ConversionPreferenceKey.metalGPU))

        var on = loaded
        on.experimentalMetalGPU = true
        ConversionPreferenceStore.save(on, to: defaults)
        let stored = ConversionPreferenceStore.load(from: defaults)
        XCTAssertTrue(stored.experimentalMetalGPU)
        XCTAssertEqual(stored.ocrRequest, .settingsMetalGPU)
        XCTAssertEqual(defaults.object(forKey: ConversionPreferenceKey.metalGPU) as? Bool, true)
    }
}
