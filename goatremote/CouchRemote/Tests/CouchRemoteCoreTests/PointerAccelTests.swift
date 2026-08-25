import XCTest
@testable import CouchRemoteCore

final class PointerAccelTests: XCTestCase {
    let accel = PointerAccel()

    func testDeadzoneEmitsNothing() {
        let p = accel.pixels(dx: 0.002, dy: 0)
        XCTAssertEqual(p.x, 0)
        XCTAssertEqual(p.y, 0)
    }

    func testSlowIsNearlyOnePixel() {
        let p = accel.pixels(dx: 0.01, dy: 0)
        // 0.01 is just above lowSpeed; should be small and precise, not a jump.
        XCTAssertGreaterThan(p.x, 1)
        XCTAssertLessThan(p.x, 20)
        XCTAssertEqual(p.y, 0)
    }

    func testFlickIsMuchFasterThanSlow() {
        let slow = accel.pixels(dx: 0.01, dy: 0).x
        let flick = accel.pixels(dx: 0.06, dy: 0).x
        XCTAssertGreaterThan(flick, slow * 4)
    }

    func testYIsFlippedForCG() {
        let p = accel.pixels(dx: 0, dy: 0.02)
        XCTAssertLessThan(p.y, 0)
        XCTAssertEqual(p.x, 0)
    }

    func testSamePhysicalSpeedAt30And60HzMatches() {
        // 0.6 pad-units/sec to the right, 1/60 s vs 1/30 s frames.
        let a = accel.pixels(dx: 0.01, dy: 0, dt: 1.0 / 60.0)
        let b = accel.pixels(dx: 0.02, dy: 0, dt: 1.0 / 30.0)
        let total60 = a.x * 2
        let total30 = b.x
        XCTAssertEqual(total60, total30, accuracy: 0.5)
    }
}
