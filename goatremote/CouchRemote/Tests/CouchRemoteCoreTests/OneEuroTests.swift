import XCTest
@testable import CouchRemoteCore

final class OneEuroTests: XCTestCase {
    func testConstantStaysConstant() {
        var f = OneEuroFilter()
        _ = f.filter(10, t: 0)
        let a = f.filter(10, t: 0.02)
        let b = f.filter(10, t: 0.04)
        XCTAssertEqual(a, 10, accuracy: 0.001)
        XCTAssertEqual(b, 10, accuracy: 0.001)
    }

    func testStepIsSmoothed() {
        var f = OneEuroFilter(minCutoff: 1.0, beta: 0.0, dCutoff: 1.0)
        _ = f.filter(0, t: 0)
        let mid = f.filter(10, t: 0.02)
        XCTAssertGreaterThan(mid, 0)
        XCTAssertLessThan(mid, 10)
    }
}
