import Foundation

public struct CircularScrollConfig: Equatable, Sendable {
    public var minRadius: Double
    public var startThreshold: Double
    public var pixelsPerRadian: Double
    public var accelMin: Double
    public var accelMax: Double
    public var accelLowSpeed: Double
    public var accelHighSpeed: Double

    public init(
        minRadius: Double = 0.35,
        startThreshold: Double = 0.35,
        pixelsPerRadian: Double = 90,
        accelMin: Double = 1.0,
        accelMax: Double = 2.8,
        accelLowSpeed: Double = 0.010,
        accelHighSpeed: Double = 0.070
    ) {
        self.minRadius = minRadius
        self.startThreshold = startThreshold
        self.pixelsPerRadian = pixelsPerRadian
        self.accelMin = accelMin
        self.accelMax = accelMax
        self.accelLowSpeed = accelLowSpeed
        self.accelHighSpeed = accelHighSpeed
    }
}

public final class CircularScrollDetector: @unchecked Sendable {
    private var config: CircularScrollConfig
    private var lastAngle: Double?
    private var accumulated: Double = 0
    private var started = false

    public init(config: CircularScrollConfig = CircularScrollConfig()) {
        self.config = config
    }

    public func reset() {
        lastAngle = nil
        accumulated = 0
        started = false
    }

    /// Radians of rotation this frame after the start threshold. 0 until circling is real.
    public func feed(x: Double, y: Double) -> Double {
        let dx = x - 0.5
        let dy = y - 0.5
        let r = (dx * dx + dy * dy).squareRoot()
        guard r >= config.minRadius else {
            lastAngle = nil
            return 0
        }
        let angle = atan2(dy, dx)
        defer { lastAngle = angle }
        guard let last = lastAngle else { return 0 }

        var delta = angle - last
        if delta > .pi { delta -= 2 * .pi }
        if delta < -.pi { delta += 2 * .pi }
        if abs(delta) > .pi / 2 { return 0 }

        let speed = abs(delta)
        let t = Self.smoothstep(config.accelLowSpeed, config.accelHighSpeed, speed)
        let gain = config.accelMin + (config.accelMax - config.accelMin) * t
        delta *= gain

        accumulated += delta
        if started {
            return delta
        }
        if abs(accumulated) >= config.startThreshold {
            started = true
            let sign = accumulated >= 0 ? 1.0 : -1.0
            return accumulated - sign * config.startThreshold
        }
        return 0
    }

    public func pixels(from radians: Double) -> Double {
        radians * config.pixelsPerRadian
    }

    static func smoothstep(_ edge0: Double, _ edge1: Double, _ x: Double) -> Double {
        guard edge1 > edge0 else { return x >= edge1 ? 1 : 0 }
        let t = min(1, max(0, (x - edge0) / (edge1 - edge0)))
        return t * t * (3 - 2 * t)
    }
}
