import XCTest
@testable import CueFluxCore

final class FooterPercentTests: XCTestCase {
    func testTextRoundsToWholePercent() {
        XCTAssertEqual(FooterPercent.text(0), "0%")
        XCTAssertEqual(FooterPercent.text(0.424), "42%")
        XCTAssertEqual(FooterPercent.text(0.425), "43%")
        XCTAssertEqual(FooterPercent.text(1), "100%")
    }

    func testVisibleOnlyWhileOptimizingWithProgressAndFraction() {
        XCTAssertTrue(FooterPercent.isVisible(isOptimizing: true, showsProgress: true, optimizeFraction: 0.4))
        XCTAssertFalse(FooterPercent.isVisible(isOptimizing: false, showsProgress: true, optimizeFraction: 0.4))
        XCTAssertFalse(FooterPercent.isVisible(isOptimizing: true, showsProgress: false, optimizeFraction: 0.4))
        XCTAssertFalse(FooterPercent.isVisible(isOptimizing: true, showsProgress: true, optimizeFraction: nil))
    }
}
