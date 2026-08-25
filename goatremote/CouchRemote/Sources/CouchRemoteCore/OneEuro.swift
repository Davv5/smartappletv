import Foundation

/// One Euro Filter — low lag at high speed, smooth at low speed.
/// Casiez, Roussel, Vogel 2012.
public struct OneEuroFilter: Sendable {
    public var minCutoff: Double
    public var beta: Double
    public var dCutoff: Double

    private var xPrev: Double?
    private var dxPrev: Double = 0
    private var tPrev: Double?
    public private(set) var dx: Double = 0

    public init(minCutoff: Double = 1.7, beta: Double = 0.03, dCutoff: Double = 1.0) {
        self.minCutoff = minCutoff
        self.beta = beta
        self.dCutoff = dCutoff
    }

    public mutating func reset() {
        xPrev = nil
        dxPrev = 0
        tPrev = nil
        dx = 0
    }

    public mutating func filter(_ x: Double, t: Double) -> Double {
        guard let tPrev, let xPrev else {
            self.tPrev = t
            self.xPrev = x
            dx = 0
            return x
        }
        let dt = max(t - tPrev, 1e-4)
        let rawDx = (x - xPrev) / dt
        let edx = Self.lowpass(rawDx, prev: dxPrev, alpha: Self.alpha(dCutoff, dt))
        dxPrev = edx
        dx = edx
        let cutoff = minCutoff + beta * abs(edx)
        let xf = Self.lowpass(x, prev: xPrev, alpha: Self.alpha(cutoff, dt))
        self.xPrev = xf
        self.tPrev = t
        return xf
    }

    static func alpha(_ cutoff: Double, _ dt: Double) -> Double {
        let tau = 1.0 / (2 * Double.pi * max(cutoff, 0.01))
        return 1.0 / (1.0 + tau / dt)
    }

    static func lowpass(_ x: Double, prev: Double, alpha: Double) -> Double {
        prev + min(1, max(0, alpha)) * (x - prev)
    }
}
