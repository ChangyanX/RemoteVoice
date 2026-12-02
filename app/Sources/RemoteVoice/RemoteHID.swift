import Foundation
import IOKit.hid

/// Buttons of the Siri Remote (3rd gen, A2854). All arrive on HID interface 0x0C:0x01, report 0xFB.
enum RemoteButton: String, CaseIterable, Codable {
    case up, down, left, right, select, back, tv, playPause, volumeUp, volumeDown, mute, siri, power

    init?(page: UInt32, usage: UInt32) {
        switch (page, usage) {
        case (0x0C, 0x42): self = .up
        case (0x0C, 0x43): self = .down
        case (0x0C, 0x44): self = .left
        case (0x0C, 0x45): self = .right
        case (0x0C, 0x80): self = .select
        case (0x01, 0x86): self = .back
        case (0x0C, 0x60): self = .tv
        case (0x0C, 0xCD): self = .playPause
        case (0x0C, 0xE9): self = .volumeUp
        case (0x0C, 0xEA): self = .volumeDown
        case (0x0C, 0xE2): self = .mute
        case (0x0C, 0x04): self = .siri
        case (0x0C, 0x30): self = .power
        default: return nil
        }
    }
}

/// Watches the Siri Remote's button interface. Callbacks run on the main run loop.
final class RemoteHID {
    static let vendorID = 0x004C
    static let productID = 0x0315

    var onConnectionChange: ((Bool) -> Void)?
    var onButton: ((RemoteButton, Bool) -> Void)?

    private let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
    private(set) var connectedDevices = 0
    private(set) var openResult: IOReturn = kIOReturnNotOpen

    var isConnected: Bool { connectedDevices > 0 }

    func start() {
        IOHIDManagerSetDeviceMatching(manager, [
            kIOHIDVendorIDKey: Self.vendorID,
            kIOHIDProductIDKey: Self.productID,
            kIOHIDPrimaryUsagePageKey: 0x0C,
            kIOHIDPrimaryUsageKey: 0x01,
        ] as CFDictionary)
        let context = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerRegisterDeviceMatchingCallback(manager, { ctx, _, _, _ in
            let me = Unmanaged<RemoteHID>.fromOpaque(ctx!).takeUnretainedValue()
            me.connectedDevices += 1
            Log.info("remote connected")
            me.onConnectionChange?(true)
        }, context)
        IOHIDManagerRegisterDeviceRemovalCallback(manager, { ctx, _, _, _ in
            let me = Unmanaged<RemoteHID>.fromOpaque(ctx!).takeUnretainedValue()
            me.connectedDevices = max(0, me.connectedDevices - 1)
            Log.info("remote disconnected")
            me.onConnectionChange?(me.isConnected)
        }, context)
        IOHIDManagerRegisterInputValueCallback(manager, { ctx, _, _, value in
            let me = Unmanaged<RemoteHID>.fromOpaque(ctx!).takeUnretainedValue()
            let element = IOHIDValueGetElement(value)
            guard let button = RemoteButton(page: IOHIDElementGetUsagePage(element),
                                            usage: IOHIDElementGetUsage(element)) else { return }
            me.onButton?(button, IOHIDValueGetIntegerValue(value) != 0)
        }, context)
        IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
        openResult = IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone))
        Log.info("HID open result: \(String(format: "0x%08x", UInt32(bitPattern: openResult)))")
    }
}
