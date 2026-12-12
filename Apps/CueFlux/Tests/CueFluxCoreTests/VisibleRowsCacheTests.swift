import XCTest
@testable import CueFluxCore

final class VisibleRowsCacheTests: XCTestCase {
    func testTwoReadsCallComputeOnceAndReturnTheSameArray() {
        var cache = VisibleRowsCache<Int>()
        var counter = 0
        let first = cache.rows {
            counter += 1
            return [1, 2, 3]
        }
        let second = cache.rows {
            counter += 1
            return [9]
        }
        XCTAssertEqual(first, [1, 2, 3])
        XCTAssertEqual(second, [1, 2, 3])
        XCTAssertEqual(first, second)
        XCTAssertEqual(cache.computeCount, 1)
        XCTAssertEqual(counter, 1)
    }

    func testInvalidateThenReadCallsComputeAgain() {
        var cache = VisibleRowsCache<Int>()
        var counter = 0
        let first = cache.rows {
            counter += 1
            return [1]
        }
        cache.invalidate()
        let second = cache.rows {
            counter += 1
            return [2]
        }
        XCTAssertEqual(first, [1])
        XCTAssertEqual(second, [2])
        XCTAssertEqual(cache.computeCount, 2)
        XCTAssertEqual(counter, 2)
    }

    func testInvalidateBeforeAnyReadIsHarmless() {
        var cache = VisibleRowsCache<Int>()
        var counter = 0
        cache.invalidate()
        let result = cache.rows {
            counter += 1
            return [4, 5]
        }
        XCTAssertEqual(result, [4, 5])
        XCTAssertEqual(cache.computeCount, 1)
        XCTAssertEqual(counter, 1)
    }

    func testEmptyResultIsCached() {
        var cache = VisibleRowsCache<Int>()
        var counter = 0
        let first = cache.rows {
            counter += 1
            return []
        }
        let second = cache.rows {
            counter += 1
            return [1]
        }
        XCTAssertEqual(first, [])
        XCTAssertEqual(second, [])
        XCTAssertEqual(cache.computeCount, 1)
        XCTAssertEqual(counter, 1)
    }

    func testManyReadsAfterOneComputeStayAtOne() {
        var cache = VisibleRowsCache<Int>()
        var counter = 0
        for _ in 0..<100 {
            let result = cache.rows {
                counter += 1
                return [7]
            }
            XCTAssertEqual(result, [7])
        }
        XCTAssertEqual(cache.computeCount, 1)
        XCTAssertEqual(counter, 1)
    }
}
