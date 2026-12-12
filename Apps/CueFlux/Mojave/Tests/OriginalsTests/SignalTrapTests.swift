import XCTest
@testable import CueFluxMojaveCore

final class SignalTrapTests: XCTestCase {
    func testWatchesSixFatalSignalsOnTheMac() {
        #if canImport(Darwin)
        XCTAssertEqual(Set(SignalTrap.watched), [SIGSEGV, SIGBUS, SIGILL, SIGTRAP, SIGABRT, SIGFPE])
        #else
        XCTAssertTrue(SignalTrap.watched.isEmpty)
        XCTAssertFalse(SignalTrap.arm(writingTo: "/tmp/unused"))
        #endif
    }
}
