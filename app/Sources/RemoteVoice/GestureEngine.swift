import Foundation

/// Turns raw press/release events into tap / double-tap / hold / repeat, then runs the bound action.
/// Runs on the main thread.
///
/// - Only `tap` bound            → fires on press (no added latency)
/// - `repeat: true`              → fires on press, then repeats while held
/// - `hold: pushToTalk`          → press starts talking, release stops (nothing else on that button)
/// - `hold: emojiWheel`         → after the hold delay the wheel opens; release closes it (types the pick)
/// - `doubleTap` / `hold` bound  → tap fires on release (after the double-tap window if doubleTap is bound)
final class GestureEngine {
    var config = RemoteConfig.default
    var currentBundleID: () -> String? = { nil }
    var perform: (Action) -> Void = { _ in }
    var pushToTalk: (Bool) -> Void = { _ in }
    var emojiWheel: (Bool) -> Void = { _ in }
    var onGesture: ((RemoteButton, String) -> Void)?

    private struct ButtonState {
        var down = false
        var holdFired = false
        var holdTimer: DispatchWorkItem?
        var repeatTimer: Timer?
        var pendingTap: DispatchWorkItem?
        var binding: ButtonBinding?      // binding captured at press time (app may change mid-gesture)
        var talking = false
        var wheel = false
    }
    private var states: [RemoteButton: ButtonState] = [:]

    func handle(_ button: RemoteButton, down: Bool) {
        var s = states[button] ?? ButtonState()
        if down {
            guard !s.down else { return }
            s.down = true
            s.holdFired = false
            let binding = config.binding(for: button, bundleID: currentBundleID())
            s.binding = binding
            guard let binding else { states[button] = s; return }

            if binding.hold == .pushToTalk {
                s.talking = true
                states[button] = s
                pushToTalk(true)
                onGesture?(button, "hold→talk")
                return
            }
            if binding.repeat == true, let tap = binding.tap {
                fire(button, "tap", tap)
                let t = config.timing
                let first = Timer(timeInterval: Double(t.repeatDelayMs) / 1000, repeats: false) { [weak self] _ in
                    guard let self, self.states[button]?.down == true else { return }
                    let rep = Timer(timeInterval: Double(t.repeatIntervalMs) / 1000, repeats: true) { [weak self] timer in
                        guard let self, self.states[button]?.down == true else { timer.invalidate(); return }
                        self.perform(tap)
                    }
                    RunLoop.main.add(rep, forMode: .common)
                    self.states[button]?.repeatTimer = rep
                }
                RunLoop.main.add(first, forMode: .common)
                s.repeatTimer = first
                states[button] = s
                return
            }
            if binding.doubleTap == nil && binding.hold == nil {
                if let tap = binding.tap { fire(button, "tap", tap) }
                states[button] = s
                return
            }
            if let hold = binding.hold {
                let work = DispatchWorkItem { [weak self] in
                    guard let self, self.states[button]?.down == true else { return }
                    self.states[button]?.holdFired = true
                    self.states[button]?.pendingTap?.cancel()
                    self.states[button]?.pendingTap = nil
                    if hold == .emojiWheel {
                        self.states[button]?.wheel = true
                        self.onGesture?(button, "hold→emojiWheel")
                        self.emojiWheel(true)
                    } else {
                        self.fire(button, "hold", hold)
                    }
                }
                s.holdTimer = work
                DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(config.timing.holdMs), execute: work)
            }
            states[button] = s
        } else {
            guard s.down else { return }
            s.down = false
            s.holdTimer?.cancel(); s.holdTimer = nil
            s.repeatTimer?.invalidate(); s.repeatTimer = nil
            if s.talking {
                s.talking = false
                states[button] = s
                pushToTalk(false)
                return
            }
            if s.wheel {
                s.wheel = false
                states[button] = s
                emojiWheel(false)
                return
            }
            guard let binding = s.binding, binding.repeat != true, !s.holdFired,
                  binding.doubleTap != nil || binding.hold != nil else { states[button] = s; return }

            if let doubleTap = binding.doubleTap {
                if let pending = s.pendingTap {
                    pending.cancel()
                    s.pendingTap = nil
                    states[button] = s
                    fire(button, "doubleTap", doubleTap)
                    return
                }
                let work = DispatchWorkItem { [weak self] in
                    self?.states[button]?.pendingTap = nil
                    if let tap = binding.tap { self?.fire(button, "tap", tap) }
                }
                s.pendingTap = work
                states[button] = s
                DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(config.timing.doubleTapMs), execute: work)
                return
            }
            states[button] = s
            if let tap = binding.tap { fire(button, "tap", tap) }
        }
    }

    /// Release everything (remote disconnected, mapping paused, quitting).
    func reset() {
        for (button, s) in states {
            s.holdTimer?.cancel()
            s.repeatTimer?.invalidate()
            s.pendingTap?.cancel()
            if s.talking { pushToTalk(false) }
            if s.wheel { emojiWheel(false) }
            states[button] = nil
        }
    }

    private func fire(_ button: RemoteButton, _ gesture: String, _ action: Action) {
        onGesture?(button, gesture)
        perform(action)
    }
}
