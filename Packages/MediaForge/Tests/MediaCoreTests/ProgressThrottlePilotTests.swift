import Foundation
import MediaCore
import Testing

@Suite("ProgressThrottle pilot")
struct ProgressThrottlePilotTests {
    @Test func firstTickPublishes() {
        var throttle = ProgressThrottle(minimumInterval: 0.1)
        let start = Date(timeIntervalSince1970: 1000)
        let published = throttle.shouldPublish(at: start)
        #expect(published)
    }

    @Test func tickInsideTheIntervalIsDropped() {
        var throttle = ProgressThrottle(minimumInterval: 0.1)
        let start = Date(timeIntervalSince1970: 1000)
        let published = throttle.shouldPublish(at: start)
        #expect(published)
        let insideInterval = throttle.shouldPublish(at: start.addingTimeInterval(0.05))
        #expect(!insideInterval)
    }

    @Test func resetPublishesAgainInsideTheInterval() {
        var throttle = ProgressThrottle(minimumInterval: 0.1)
        let start = Date(timeIntervalSince1970: 1000)
        let published = throttle.shouldPublish(at: start)
        #expect(published)
        throttle.reset()
        let afterReset = throttle.shouldPublish(at: start.addingTimeInterval(0.05))
        #expect(afterReset)
    }
}
