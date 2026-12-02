// HIDProbe: log every HID value / raw report from the Siri Remote (A2854, VID 0x004C PID 0x0315).
// Build: swiftc -O HIDProbe.swift -o hidprobe   Run: ./hidprobe [seconds]
import Foundation
import IOKit.hid

let vendorID = 0x004C
let productID = 0x0315
let start = Date()

func ts() -> String { String(format: "%7.3f", Date().timeIntervalSince(start)) }

func prop(_ dev: IOHIDDevice, _ key: String) -> Int {
    (IOHIDDeviceGetProperty(dev, key as CFString) as? NSNumber)?.intValue ?? -1
}

func iface(_ dev: IOHIDDevice) -> String {
    String(format: "if[%04X:%04X]", prop(dev, kIOHIDPrimaryUsagePageKey), prop(dev, kIOHIDPrimaryUsageKey))
}

let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
IOHIDManagerSetDeviceMatching(manager, [
    kIOHIDVendorIDKey: vendorID,
    kIOHIDProductIDKey: productID,
] as CFDictionary)

// Keep report buffers alive for the lifetime of the process.
var reportBuffers: [UnsafeMutablePointer<UInt8>] = []

IOHIDManagerRegisterDeviceMatchingCallback(manager, { _, _, _, dev in
    let transport = IOHIDDeviceGetProperty(dev, kIOHIDTransportKey as CFString) as? String ?? "?"
    let maxIn = prop(dev, kIOHIDMaxInputReportSizeKey)
    print("\(ts()) + device \(iface(dev)) transport=\(transport) maxInputReport=\(maxIn)")
    if maxIn > 0 {
        let buf = UnsafeMutablePointer<UInt8>.allocate(capacity: maxIn)
        reportBuffers.append(buf)
        IOHIDDeviceRegisterInputReportCallback(dev, buf, maxIn, { ctx, _, sender, _, reportID, report, len in
            let dev = Unmanaged<IOHIDDevice>.fromOpaque(ctx!).takeUnretainedValue()
            let bytes = (0..<len).map { String(format: "%02X", report[$0]) }.joined(separator: " ")
            print("\(ts())   report \(iface(dev)) id=\(reportID) len=\(len): \(bytes)")
        }, Unmanaged.passUnretained(dev).toOpaque())
    }
}, nil)

IOHIDManagerRegisterDeviceRemovalCallback(manager, { _, _, _, dev in
    print("\(ts()) - device \(iface(dev))")
}, nil)

IOHIDManagerRegisterInputValueCallback(manager, { _, _, _, value in
    let el = IOHIDValueGetElement(value)
    let page = IOHIDElementGetUsagePage(el)
    let usage = IOHIDElementGetUsage(el)
    let v = IOHIDValueGetIntegerValue(value)
    if usage == 0xFFFFFFFF || (page == 0 && usage == 0) { return }
    let dev = IOHIDElementGetDevice(el)
    print(String(format: "%@   value %@ page=0x%02X usage=0x%02X value=%ld", ts(), iface(dev), page, usage, v))
}, nil)

IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
let rc = IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone))
print("IOHIDManagerOpen -> 0x\(String(UInt32(bitPattern: rc), radix: 16))" + (rc == kIOReturnSuccess ? " (ok)" : " (need Input Monitoring permission?)"))
setvbuf(stdout, nil, _IOLBF, 0)

let seconds = CommandLine.arguments.count > 1 ? Double(CommandLine.arguments[1]) ?? 60 : 60
DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { print("\(ts()) done"); exit(0) }
CFRunLoopRun()
