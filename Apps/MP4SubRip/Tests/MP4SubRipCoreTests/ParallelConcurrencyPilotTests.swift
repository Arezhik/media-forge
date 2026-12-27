import MP4SubRipCore
import Testing

@Suite("ParallelConcurrency pilot")
struct ParallelConcurrencyPilotTests {
    @Test func clampStaysInsideTwoThroughEight() {
        #expect(ParallelConcurrency.clamped(1) == 2)
        #expect(ParallelConcurrency.clamped(8) == 8)
        #expect(ParallelConcurrency.clamped(9) == 8)
    }

    @Test func oneAtATimeAdmitsASingleJob() {
        #expect(ParallelConcurrency.admitted(pending: 4, mode: .oneAtATime, concurrency: 8) == 1)
    }

    @Test func parallelAdmitsThePendingFilesThatFit() {
        #expect(ParallelConcurrency.admitted(pending: 10, mode: .parallel, concurrency: 3) == 3)
        #expect(ParallelConcurrency.admitted(pending: 2, mode: .parallel, concurrency: 8) == 2)
    }
}
