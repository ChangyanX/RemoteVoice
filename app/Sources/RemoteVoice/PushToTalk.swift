import ApplicationServices
import Foundation

/// Holds a key (Fn by default — Doubao IME "long-press Fn") while the Siri key is held, and routes the remote's
/// voice into the virtual mic only during the press (+ pre-roll before, tail after). All methods run on `queue`.
final class PushToTalk {
    struct Settings {
        var holdKeyCode: CGKeyCode = 63          // kVK_Function
        var holdFlags: CGEventFlags = .maskSecondaryFn
        var preRollMilliseconds = 240
        var tailSeconds = 0.35
        var maxHoldSeconds = 60.0
    }

    var settings = Settings()
    var onActiveChange: ((Bool) -> Void)?
    private(set) var isActive = false

    private let queue: DispatchQueue
    private let mic: VirtualMicOutput
    private var gateOpenUntil = Date.distantPast
    private var preRoll: [Int16] = []
    private var keyDown = false
    private var generation = 0
    private var sessionFrames = 0
    private var skipFrames = 0

    init(queue: DispatchQueue, mic: VirtualMicOutput) {
        self.queue = queue
        self.mic = mic
    }

    // MARK: Voice in (from RemoteMicStream, on queue)

    func handleVoice(_ pcm: [Int16]) {
        if isActive || Date() < gateOpenUntil {
            if skipFrames > 0 { skipFrames -= 1; return }
            sessionFrames += 1
            mic.play(pcm[...])
        } else {
            preRoll.append(contentsOf: pcm)
            let max = 16 * settings.preRollMilliseconds
            if preRoll.count > max { preRoll.removeFirst(preRoll.count - max) }
        }
    }

    // MARK: Siri key

    func press() {
        guard !isActive else { return }
        mic.ensureRoute()
        isActive = true
        generation += 1
        sessionFrames = 0
        skipFrames = preRoll.isEmpty ? 1 : 0   // first frame of a fresh stream carries a click
        mic.play(preRoll[...])
        preRoll.removeAll()
        postHoldKey(true)
        onActiveChange?(true)
        Log.info("ptt: start")
        let gen = generation
        queue.asyncAfter(deadline: .now() + settings.maxHoldSeconds) { [weak self] in
            guard let self, self.isActive, self.generation == gen else { return }
            Log.info("ptt: watchdog release")
            self.release()
        }
    }

    func release() {
        guard isActive else { return }
        isActive = false
        gateOpenUntil = Date().addingTimeInterval(settings.tailSeconds)
        let gen = generation
        queue.asyncAfter(deadline: .now() + settings.tailSeconds) { [weak self] in
            guard let self, self.generation == gen, !self.isActive else { return }
            self.postHoldKey(false)
            self.onActiveChange?(false)
            Log.info(String(format: "ptt: stop (%d frames ≈ %.1f s)", self.sessionFrames, Double(self.sessionFrames) * 0.02))
        }
    }

    /// Safety: always let go of the held key (disconnect, quit).
    func forceRelease() {
        isActive = false
        gateOpenUntil = .distantPast
        postHoldKey(false)
        onActiveChange?(false)
    }

    private func postHoldKey(_ down: Bool) {
        guard down != keyDown,
              let event = CGEvent(keyboardEventSource: CGEventSource(stateID: .hidSystemState),
                                  virtualKey: settings.holdKeyCode, keyDown: down) else { return }
        if settings.holdKeyCode == 63 {
            event.type = .flagsChanged
            event.flags = down ? settings.holdFlags : []
        }
        event.post(tap: .cghidEventTap)
        keyDown = down
    }
}
