import XCTest
@testable import CueFluxMojaveCore

final class VisibleRowsCacheTests: XCTestCase {
    func testTwoReadsComputeOnceAndReturnTheSameArray() {
        var cache = VisibleRowsCache<Int>()
        var calls = 0
        let first = cache.rows {
            calls += 1
            return [1, 2, 3]
        }
        let second = cache.rows {
            calls += 1
            return [9]
        }
        XCTAssertEqual(calls, 1)
        XCTAssertEqual(cache.computeCount, 1)
        XCTAssertEqual(first, [1, 2, 3])
        XCTAssertEqual(second, [1, 2, 3])
    }

    func testInvalidateThenReadComputesAgain() {
        var cache = VisibleRowsCache<Int>()
        var calls = 0
        var value = [1]
        let first = cache.rows {
            calls += 1
            return value
        }
        cache.invalidate()
        value = [2, 4]
        let second = cache.rows {
            calls += 1
            return value
        }
        XCTAssertEqual(calls, 2)
        XCTAssertEqual(cache.computeCount, 2)
        XCTAssertEqual(first, [1])
        XCTAssertEqual(second, [2, 4])
    }

    func testInvalidateBeforeAnyReadIsHarmless() {
        var cache = VisibleRowsCache<Int>()
        cache.invalidate()
        var calls = 0
        let rows = cache.rows {
            calls += 1
            return [7]
        }
        XCTAssertEqual(calls, 1)
        XCTAssertEqual(cache.computeCount, 1)
        XCTAssertEqual(rows, [7])
    }

    func testEmptyResultIsCached() {
        var cache = VisibleRowsCache<Int>()
        var calls = 0
        let first = cache.rows {
            calls += 1
            return []
        }
        let second = cache.rows {
            calls += 1
            return [1]
        }
        XCTAssertEqual(calls, 1)
        XCTAssertEqual(cache.computeCount, 1)
        XCTAssertEqual(first, [])
        XCTAssertEqual(second, [])
    }

    func testManyReadsAfterOneComputeStayCached() {
        var cache = VisibleRowsCache<Int>()
        var calls = 0
        for _ in 0..<100 {
            let rows = cache.rows {
                calls += 1
                return [5, 6]
            }
            XCTAssertEqual(rows, [5, 6])
        }
        XCTAssertEqual(calls, 1)
        XCTAssertEqual(cache.computeCount, 1)
    }
}
