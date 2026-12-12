import XCTest
@testable import CueFluxCore

final class FatalSignalHandlerTests: XCTestCase {
    func testCoversTheSixFatalSignalsOnDarwinAndNoneOnLinux() {
        #if canImport(Darwin)
        XCTAssertEqual(Set(FatalSignalHandler.signals), [SIGSEGV, SIGBUS, SIGILL, SIGTRAP, SIGABRT, SIGFPE])
        #else
        XCTAssertTrue(FatalSignalHandler.signals.isEmpty)
        XCTAssertFalse(FatalSignalHandler.install(breadcrumbPath: "/tmp/unused"))
        #endif
    }
}
