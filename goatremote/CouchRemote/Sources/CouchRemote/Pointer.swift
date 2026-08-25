import AppKit
import CouchRemoteCore
import Foundation
import MultitouchSupportShim

/// Direct clickpad cursor. Post on the Multitouch callback thread — no One Euro,
/// no display-link prediction. Those unglue the pointer from the finger.
/// Accel/deadzone match the proven Siri Remote clickpad curve.
final class Pointer {
    private(set) var isRunning = false
    private let accel = PointerAccel()
    private let wheel = CircularScrollDetector()
    private var last: CGPoint?
    private var lastTime: Double = 0
    private var lastSize: CGFloat = 0
    private var freezeFrames = 0
    private var circularEligible = false
    private var circularActive = false
    private var mouseDown = false
    private var accum = CGPoint.zero
    private var displayBounds: [CGRect] = []
    private var lastTouchAt = Date.distantPast
    private var frames = 0
    private var rateWindow: Double = 0
    private let source = CGEventSource(stateID: .hidSystemState)
    private var clickState = 1
    private var lastClickTime: TimeInterval = 0

    var isTouching: Bool {
        Date().timeIntervalSince(lastTouchAt) < 0.25
    }

    func start() {
        if isRunning { return }
        refreshDisplays()
        let ctx = Unmanaged.passUnretained(self).toOpaque()
        isRunning = CRMultitouchStart(touchFrame, ctx) != 0
        Log.line(isRunning ? "trackpad: attached" : "trackpad: no external Multitouch device yet")
    }

    func stop() {
        if isRunning {
            CRMultitouchStop()
            isRunning = false
        }
        resetGesture()
    }

    func hidClick(pressed: Bool) {
        if pressed {
            freezeFrames = 12
            if !mouseDown {
                postClickEvent(.leftMouseDown)
                mouseDown = true
            }
        } else if mouseDown {
            postClickEvent(.leftMouseUp)
            mouseDown = false
        }
        Log.line("click: HID select \(pressed ? "down" : "up")")
    }

    fileprivate func ingest(_ touches: [CRTouch], timestamp: Double) {
        lastTouchAt = Date()
        guard !touches.isEmpty else {
            endTouch()
            return
        }

        if touches.count >= 2 {
            wheel.reset()
            circularActive = false
            let p = CGPoint(x: CGFloat(touches[0].x), y: CGFloat(touches[0].y))
            if let last {
                postScroll(dx: -(p.x - last.x) * 150, dy: (p.y - last.y) * 150)
            }
            self.last = p
            return
        }

        let t = touches[0]
        guard t.state == 3 || t.state == 4 else {
            endTouch()
            return
        }

        let p = CGPoint(x: CGFloat(t.x), y: CGFloat(t.y))
        let size = CGFloat(t.size)
        countRate(timestamp)

        if last == nil {
            last = p
            lastTime = timestamp
            lastSize = size
            freezeFrames = 0
            circularActive = false
            accum = .zero
            wheel.reset()
            circularEligible = hypot(Double(p.x) - 0.5, Double(p.y) - 0.5) >= 0.35
            return
        }

        let dx = p.x - last!.x
        let dy = p.y - last!.y
        let mag = hypot(dx, dy)
        let rise = size - lastSize
        lastSize = size

        if circularEligible {
            let radians = wheel.feed(x: Double(p.x), y: Double(p.y))
            if radians != 0 { circularActive = true }
            if circularActive {
                last = p
                postScroll(dx: 0, dy: CGFloat(wheel.pixels(from: radians)))
                return
            }
        }

        // Press freeze only. Does not click. Click is HID select.
        if rise > 0.12 && mag < 0.025 {
            freezeFrames = 12
        }
        if freezeFrames > 0 && mag < 0.025 {
            freezeFrames -= 1
            last = p
            return
        }
        freezeFrames = 0

        // Keep the last-point anchor on deadzone frames so slow motion accumulates.
        if mag < CGFloat(accel.deadzone) {
            return
        }

        last = p
        let dt = timestamp > lastTime ? timestamp - lastTime : 1.0 / 60.0
        lastTime = timestamp
        let px = accel.pixels(dx: Double(dx), dy: Double(dy), dt: dt)
        move(deltaX: CGFloat(px.x), deltaY: CGFloat(px.y))
    }

    private func move(deltaX: CGFloat, deltaY: CGFloat) {
        accum.x += deltaX
        accum.y += deltaY
        let moveX = accum.x.rounded(.towardZero)
        let moveY = accum.y.rounded(.towardZero)
        guard moveX != 0 || moveY != 0 else { return }
        accum.x -= moveX
        accum.y -= moveY
        let pos = CGEvent(source: nil)?.location ?? .zero
        let target = clamp(CGPoint(x: pos.x + moveX, y: pos.y + moveY), from: pos)
        let type: CGEventType = mouseDown ? .leftMouseDragged : .mouseMoved
        guard let event = CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: target, mouseButton: .left) else { return }
        event.post(tap: .cghidEventTap)
    }

    private func endTouch() {
        last = nil
        lastTime = 0
        freezeFrames = 0
        circularEligible = false
        circularActive = false
        accum = .zero
        wheel.reset()
    }

    private func resetGesture() {
        endTouch()
        mouseDown = false
    }

    private func postClickEvent(_ type: CGEventType) {
        let now = ProcessInfo.processInfo.systemUptime
        if type == .leftMouseDown {
            if now - lastClickTime <= NSEvent.doubleClickInterval {
                clickState = min(clickState + 1, 3)
            } else {
                clickState = 1
            }
            lastClickTime = now
        }
        let loc = CGEvent(source: nil)?.location ?? .zero
        guard let event = CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: loc, mouseButton: .left) else { return }
        event.setIntegerValueField(.mouseEventClickState, value: Int64(clickState))
        event.post(tap: .cghidEventTap)
    }

    private func clamp(_ target: CGPoint, from current: CGPoint) -> CGPoint {
        if displayBounds.contains(where: { $0.contains(target) }) { return target }
        let home = displayBounds.first(where: { $0.contains(current) }) ?? displayBounds.first
        guard let r = home else { return target }
        return CGPoint(
            x: min(max(target.x, r.minX), r.maxX - 1),
            y: min(max(target.y, r.minY), r.maxY - 1)
        )
    }

    private func refreshDisplays() {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16)
        var count: UInt32 = 0
        guard CGGetActiveDisplayList(16, &ids, &count) == .success else { return }
        displayBounds = ids.prefix(Int(count)).map { CGDisplayBounds($0) }
    }

    private func countRate(_ timestamp: Double) {
        if rateWindow == 0 { rateWindow = timestamp }
        frames += 1
        let elapsed = timestamp - rateWindow
        if elapsed >= 1 {
            Log.line(String(format: "trackpad: %.0f Hz", Double(frames) / elapsed))
            frames = 0
            rateWindow = timestamp
        }
    }
}

func postMouse(_ type: CGEventType, at point: CGPoint? = nil) {
    let loc = point ?? (CGEvent(source: nil)?.location ?? .zero)
    let button: CGMouseButton = (type == .rightMouseDown || type == .rightMouseUp) ? .right : .left
    CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: loc, mouseButton: button)?.post(tap: .cghidEventTap)
}

func postClick(right: Bool = false, down: Bool) {
    postMouse(right ? (down ? .rightMouseDown : .rightMouseUp) : (down ? .leftMouseDown : .leftMouseUp))
}

func postScroll(dx: CGFloat, dy: CGFloat) {
    let x = Int32(dx.rounded())
    let y = Int32(dy.rounded())
    guard x != 0 || y != 0 else { return }
    CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: y, wheel2: x, wheel3: 0)?.post(tap: .cghidEventTap)
}

func cursorPoint() -> CGPoint { CGEvent(source: nil)?.location ?? .zero }
func cgCursor() -> CGPoint { cursorPoint() }

private func touchFrame(_ touches: UnsafePointer<CRTouch>?, count: Int32, timestamp: Double, ctx: UnsafeMutableRawPointer?) {
    guard let ctx else { return }
    let copy: [CRTouch]
    if let touches, count > 0 {
        copy = Array(UnsafeBufferPointer(start: touches, count: Int(count)))
    } else {
        copy = []
    }
    Unmanaged<Pointer>.fromOpaque(ctx).takeUnretainedValue().ingest(copy, timestamp: timestamp)
}
