import Foundation
import MediaCore
import Testing

@Suite("ProgressThrottle pilot")
struct ProgressThrottlePilotTests {
    @Test func firstTickPublishes() {
        var throttle = ProgressThrottle(minimumInterval: 0.1)
        let start = Date(timeIntervalSince1970: 1000)
        #expect(throttle.shouldPublish(at: start))
    }

    @Test func tickInsideTheIntervalIsDropped() {
        var throttle = ProgressThrottle(minimumInterval: 0.1)
        let start = Date(timeIntervalSince1970: 1000)
        #expect(throttle.shouldPublish(at: start))
        #expect(!throttle.shouldPublish(at: start.addingTimeInterval(0.05)))
    }

    @Test func resetPublishesAgainInsideTheInterval() {
        var throttle = ProgressThrottle(minimumInterval: 0.1)
        let start = Date(timeIntervalSince1970: 1000)
        #expect(throttle.shouldPublish(at: start))
        throttle.reset()
        #expect(throttle.shouldPublish(at: start.addingTimeInterval(0.05)))
    }
}
