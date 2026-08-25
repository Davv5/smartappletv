import Foundation

/// Velocity-based pointer acceleration for the Siri Remote clickpad.
/// `lowSpeed` / `highSpeed` are per-frame magnitudes at 60 Hz. Callers pass `dt`
/// so 33 Hz and 65 Hz BLE frames use the same physical-speed curve.
public struct PointerAccel: Equatable, Sendable {
    public var cursorScale: Double
    public var cursorSpeed: Double
    public var accelMin: Double
    public var accelMax: Double
    public var lowSpeed: Double
    public var highSpeed: Double
    public var accelCurve: Double
    public var deadzone: Double

    public init(
        cursorScale: Double = 500,
        cursorSpeed: Double = 1.55,
        accelMin: Double = 0.38,
        accelMax: Double = 3.1,
        lowSpeed: Double = 0.008,
        highSpeed: Double = 0.06,
        accelCurve: Double = 1.2,
        deadzone: Double = 0.006
    ) {
        self.cursorScale = cursorScale
        self.cursorSpeed = cursorSpeed
        self.accelMin = accelMin
        self.accelMax = accelMax
        self.lowSpeed = lowSpeed
        self.highSpeed = highSpeed
        self.accelCurve = accelCurve
        self.deadzone = deadzone
    }

    /// Assumes a 60 Hz frame. Prefer `pixels(dx:dy:dt:)`.
    public func pixels(dx: Double, dy: Double) -> (x: Double, y: Double) {
        pixels(dx: dx, dy: dy, dt: 1.0 / 60.0)
    }

    /// Pixel delta. Y is already flipped for top-left CG coordinates (add both axes).
    public func pixels(dx: Double, dy: Double, dt: Double) -> (x: Double, y: Double) {
        let dist = hypot(dx, dy)
        if dist < deadzone { return (0, 0) }
        let frame = min(max(dt, 1.0 / 120.0), 1.0 / 20.0)
        // Physical pad-speed (units/sec), independent of BLE rate.
        let speed = dist / frame
        let low = lowSpeed * 60
        let high = highSpeed * 60
        var t = CircularScrollDetector.smoothstep(low, high, speed)
        if accelCurve != 1, t > 0 { t = pow(t, accelCurve) }
        let mul = accelMin + (accelMax - accelMin) * t
        let scale = cursorScale * cursorSpeed * mul
        return (dx * scale, -dy * scale)
    }
}
