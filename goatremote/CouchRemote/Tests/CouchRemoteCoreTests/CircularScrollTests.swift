import XCTest
@testable import CouchRemoteCore

final class CircularScrollTests: XCTestCase {
    func testCenterDoesNotScroll() {
        let d = CircularScrollDetector()
        XCTAssertEqual(d.feed(x: 0.5, y: 0.5), 0)
        XCTAssertEqual(d.feed(x: 0.52, y: 0.51), 0)
    }

    func testNeedsSustainedRotationBeforeScroll() {
        let d = CircularScrollDetector(config: CircularScrollConfig(startThreshold: 0.4, accelMin: 1, accelMax: 1))
        // One step on the ring is not enough.
        _ = d.feed(x: 0.9, y: 0.5)
        XCTAssertEqual(d.feed(x: 0.89, y: 0.55), 0, accuracy: 0.0001)
    }

    func testCircleEventuallyEmits() {
        let d = CircularScrollDetector(config: CircularScrollConfig(
            minRadius: 0.3,
            startThreshold: 0.3,
            accelMin: 1,
            accelMax: 1
        ))
        var total = 0.0
        let steps = 24
        for i in 0...steps {
            let a = Double(i) / Double(steps) * 2 * .pi
            total += d.feed(x: 0.5 + 0.4 * cos(a), y: 0.5 + 0.4 * sin(a))
        }
        XCTAssertGreaterThan(abs(total), 0.2)
    }
}
