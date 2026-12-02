// SiriFn: hold the Siri Remote's Siri side button → hold Fn (Doubao IME "long-press Fn" voice input).
// Build: swiftc -O SiriFn.swift -o sirifn   Run: ./sirifn [seconds] [hid|session]
import ApplicationServices
import Foundation
import IOKit.hid

setvbuf(stdout, nil, _IOLBF, 0)
let start = Date()
func log(_ s: String) { print(String(format: "%7.3f ", Date().timeIntervalSince(start)) + s) }

let fnKeyCode: CGKeyCode = 63 // kVK_Function
let maxHoldSeconds = 60.0
let tap: CGEventTapLocation = CommandLine.arguments.count > 2 && CommandLine.arguments[2] == "session"
    ? .cgSessionEventTap : .cghidEventTap

var fnDown = false
var holdGeneration = 0

func postFn(_ down: Bool) {
    guard down != fnDown else { return }
    let src = CGEventSource(stateID: .hidSystemState)
    guard let ev = CGEvent(keyboardEventSource: src, virtualKey: fnKeyCode, keyDown: down) else {
        log("failed to create event"); return
    }
    ev.type = .flagsChanged
    ev.flags = down ? .maskSecondaryFn : []
    ev.post(tap: tap)
    fnDown = down
    log(down ? "Fn ↓" : "Fn ↑")
    if down {
        holdGeneration += 1
        let gen = holdGeneration
        DispatchQueue.main.asyncAfter(deadline: .now() + maxHoldSeconds) {
            if fnDown && gen == holdGeneration { log("watchdog: force release"); postFn(false) }
        }
    }
}

log("post access: \(CGPreflightPostEventAccess() ? "granted" : "NOT granted (requesting)") tap=\(tap == .cghidEventTap ? "hid" : "session")")
if !CGPreflightPostEventAccess() { _ = CGRequestPostEventAccess() }

let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
IOHIDManagerSetDeviceMatching(manager, [
    kIOHIDVendorIDKey: 0x004C, kIOHIDProductIDKey: 0x0315,
    kIOHIDPrimaryUsagePageKey: 0x0C, kIOHIDPrimaryUsageKey: 0x01,
] as CFDictionary)
IOHIDManagerRegisterInputValueCallback(manager, { _, _, _, value in
    let el = IOHIDValueGetElement(value)
    guard IOHIDElementGetUsagePage(el) == 0x0C, IOHIDElementGetUsage(el) == 0x04 else { return }
    postFn(IOHIDValueGetIntegerValue(value) != 0)
}, nil)
IOHIDManagerRegisterDeviceRemovalCallback(manager, { _, _, _, _ in
    log("remote disconnected"); postFn(false)
}, nil)
IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
let rc = IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone))
log("IOHIDManagerOpen -> \(rc == kIOReturnSuccess ? "ok" : String(format: "0x%08x", UInt32(bitPattern: rc)))")

for sig in [SIGINT, SIGTERM] {
    signal(sig, SIG_IGN)
    let s = DispatchSource.makeSignalSource(signal: sig, queue: .main)
    s.setEventHandler { postFn(false); exit(0) }
    s.resume()
    _ = Unmanaged.passRetained(s)
}
let seconds = CommandLine.arguments.count > 1 ? Double(CommandLine.arguments[1]) ?? 120 : 120
DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { postFn(false); log("done"); exit(0) }
CFRunLoopRun()
