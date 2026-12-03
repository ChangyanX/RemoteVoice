import AppKit
import CoreGraphics

/// Turns touch frames into pointer movement, scrolling or swipe actions. Frames arrive on the
/// MultitouchSupport thread and are processed on `queue`; actions are dispatched to the main thread.
final class TouchController {
    enum Mode: String, CaseIterable {
        case cursor, scroll, swipe, off
        var title: String {
            switch self {
            case .cursor: return L("光标")
            case .scroll: return L("滚动")
            case .swipe: return L("滑动手势")
            case .off: return L("关闭")
            }
        }
    }

    var config = TouchConfig() { didSet { queue.async { self.baseMode = Mode(rawValue: self.config.mode) ?? .cursor } } }
    /// Mode forced by the frontmost app's profile (nil = use the user's mode).
    var appModeOverride: Mode? { didSet { queue.async { self.appOverride = self.appModeOverride } } }
    var onSwipe: ((Action) -> Void)?

    private let queue = DispatchQueue(label: "RemoteVoice.touch", qos: .userInteractive)
    private var baseMode: Mode = .cursor
    private var appOverride: Mode?
    private var userMode: Mode?          // set by the touchMode action (overrides config.mode)

    // gesture state (queue)
    private var touching = false
    private var startX: Float = 0, startY: Float = 0, startTime = 0.0
    private var lastX: Float = 0, lastY: Float = 0, lastTime = 0.0
    private var framesSinceDown = 0
    private var travelled: Float = 0
    private var frozenUntil = 0.0        // ignore movement around surface clicks
    private var residualX = 0.0, residualY = 0.0
    private var mouseDown = false
    private var lastPointerMove = -10.0  // uptime of the last cursor move made by the touch surface

    /// How long after moving the pointer a clickpad press still counts as a mouse click.
    static let pointingWindow = 1.0

    /// In cursor mode, a clickpad press is a mouse click only while the user is pointing (the touch
    /// surface moved the cursor within `pointingWindow`); otherwise it is the Select button and runs
    /// its mapping (e.g. Return to send a message).
    var pressIsClick: Bool {
        queue.sync { currentMode == .cursor && ProcessInfo.processInfo.systemUptime - lastPointerMove < Self.pointingWindow }
    }

    // emoji wheel: while capturing, touches steer the wheel instead of the pointer
    private var capture: ((Float, Float) -> Void)?
    private var anchorX: Float = 0, anchorY: Float = 0

    /// Start (handler) or stop (nil) sending finger displacement (pad units, y up) to `handler` on the
    /// touch queue. Displacement is measured from where the finger was when capture started or touched down.
    func capture(_ handler: ((Float, Float) -> Void)?) {
        queue.async {
            self.capture = handler
            self.anchorX = self.lastX; self.anchorY = self.lastY
            self.residualX = 0; self.residualY = 0
        }
    }

    var effectiveMode: Mode { queue.sync { currentMode } }
    private var currentMode: Mode { appOverride ?? userMode ?? baseMode }

    /// "next" cycles cursor → scroll → swipe → cursor.
    @discardableResult
    func setMode(_ name: String) -> Mode {
        queue.sync {
            if name == "next" {
                let order: [Mode] = [.cursor, .scroll, .swipe]
                let i = order.firstIndex(of: currentMode) ?? -1
                userMode = order[(i + 1) % order.count]
            } else {
                userMode = Mode(rawValue: name)
            }
            appOverride = nil
            Log.info("touch mode → \(currentMode.rawValue)")
            return currentMode
        }
    }

    func handle(_ frame: TouchFrame) {
        queue.async { self.process(frame) }
    }

    /// Surface press in cursor mode = mouse button (drag-and-drop works: press, move, release).
    func click(down: Bool) {
        queue.async {
            self.frozenUntil = ProcessInfo.processInfo.systemUptime + 0.12
            self.mouseDown = down
            self.postMouse(down ? .leftMouseDown : .leftMouseUp, at: Self.cursorLocation())
        }
    }

    // MARK: - Processing (queue)

    private func process(_ f: TouchFrame) {
        if let capture {
            if f.touching {
                if !touching { anchorX = f.x; anchorY = f.y }
                touching = true
                lastX = f.x; lastY = f.y
                capture(f.x - anchorX, f.y - anchorY)
            } else {
                touching = false   // keep the last pick when the finger lifts
            }
            return
        }
        let mode = currentMode
        guard mode != .off else { touching = false; return }
        let now = ProcessInfo.processInfo.systemUptime

        if f.touching && !touching {
            touching = true
            startX = f.x; startY = f.y; startTime = now
            lastX = f.x; lastY = f.y; lastTime = now
            framesSinceDown = 0; travelled = 0
            residualX = 0; residualY = 0
            return
        }
        if !f.touching {
            if touching { touchEnded(now: now, mode: mode) }
            touching = false
            return
        }

        framesSinceDown += 1
        let dx = f.x - lastX, dy = f.y - lastY
        let dt = max(now - lastTime, 0.001)
        lastX = f.x; lastY = f.y; lastTime = now
        travelled += hypot(dx, dy)
        // first frames after touch-down are noisy; also hold still around a surface click
        guard framesSinceDown > 2, now >= frozenUntil else { return }

        switch mode {
        case .cursor: moveCursor(dx: Double(dx), dy: Double(dy), dt: dt)
        case .scroll: scroll(dx: Double(dx), dy: Double(dy))
        case .swipe, .off: break
        }
    }

    private func touchEnded(now: Double, mode: Mode) {
        let duration = now - startTime
        let ddx = lastX - startX, ddy = lastY - startY
        switch mode {
        case .swipe:
            let distance = hypot(ddx, ddy)
            guard duration < 0.6, distance > 0.22 else { return }
            let direction = abs(ddx) > abs(ddy) ? (ddx > 0 ? "right" : "left") : (ddy > 0 ? "up" : "down")
            if let action = config.swipe[direction] {
                Log.info("touch swipe \(direction)")
                DispatchQueue.main.async { self.onSwipe?(action) }
            }
        case .cursor:
            if config.tapToClick, duration < 0.18, travelled < 0.03, !mouseDown {
                let p = Self.cursorLocation()
                postMouse(.leftMouseDown, at: p)
                postMouse(.leftMouseUp, at: p)
            }
        default: break
        }
    }

    private func moveCursor(dx: Double, dy: Double, dt: Double) {
        // normalized units → points; speed-dependent gain (pointer acceleration)
        let speed = hypot(dx, dy) / dt                         // pad widths per second
        let gain = 900 * config.cursorSpeed * (1 + config.acceleration * min(speed, 4) * 0.9)
        residualX += dx * gain
        residualY += -dy * gain                                // pad y grows upward, screen y downward
        let mx = residualX.rounded(.towardZero), my = residualY.rounded(.towardZero)
        guard mx != 0 || my != 0 else { return }
        residualX -= mx; residualY -= my
        lastPointerMove = ProcessInfo.processInfo.systemUptime
        let p = Self.cursorLocation()
        let target = Self.clampToDisplays(CGPoint(x: p.x + mx, y: p.y + my), from: p)
        postMouse(mouseDown ? .leftMouseDragged : .mouseMoved, at: target, delta: (Int64(mx), Int64(my)))
    }

    private func scroll(dx: Double, dy: Double) {
        let sign: Double = config.naturalScroll ? 1 : -1
        residualY += dy * 1400 * config.scrollSpeed * sign
        residualX += -dx * 1400 * config.scrollSpeed * sign
        let sy = Int32(residualY.rounded(.towardZero)), sx = Int32(residualX.rounded(.towardZero))
        guard sx != 0 || sy != 0 else { return }
        residualY -= Double(sy); residualX -= Double(sx)
        CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: sy, wheel2: sx, wheel3: 0)?
            .post(tap: .cghidEventTap)
    }

    // MARK: - Pointer helpers

    private func postMouse(_ type: CGEventType, at point: CGPoint, delta: (Int64, Int64)? = nil) {
        guard let event = CGEvent(mouseEventSource: CGEventSource(stateID: .hidSystemState), mouseType: type,
                                  mouseCursorPosition: point, mouseButton: .left) else { return }
        if let delta {
            event.setIntegerValueField(.mouseEventDeltaX, value: delta.0)
            event.setIntegerValueField(.mouseEventDeltaY, value: delta.1)
        }
        event.post(tap: .cghidEventTap)
    }

    static func cursorLocation() -> CGPoint { CGEvent(source: nil)?.location ?? .zero }

    /// Keep the pointer on a display: if the target is off-screen, clamp to the display it came from.
    static func clampToDisplays(_ point: CGPoint, from previous: CGPoint) -> CGPoint {
        var count: UInt32 = 0
        CGGetDisplaysWithPoint(point, 0, nil, &count)
        if count > 0 { return point }
        var id = CGDirectDisplayID(0)
        CGGetDisplaysWithPoint(previous, 1, &id, &count)
        let bounds = count > 0 ? CGDisplayBounds(id) : CGDisplayBounds(CGMainDisplayID())
        return CGPoint(x: min(max(point.x, bounds.minX), bounds.maxX - 1),
                       y: min(max(point.y, bounds.minY), bounds.maxY - 1))
    }
}
