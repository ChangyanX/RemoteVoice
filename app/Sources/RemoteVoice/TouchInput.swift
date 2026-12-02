import Foundation

/// One contact frame from the Siri Remote's touch surface (normalized 0…1, y grows upward).
struct TouchFrame {
    var touching: Bool
    var x: Float
    var y: Float
    var size: Float
    var timestamp: Double
}

/// Bridge to the private MultitouchSupport framework (loaded with dlopen). The Siri Remote (3rd gen) shows up
/// as family 145; its HID digitizer interface is silent, so this is the only way to read the touch surface.
final class TouchInput {
    static let siriRemoteFamily: Int32 = 145

    private struct MTPoint { var x: Float; var y: Float }
    private struct MTVector { var pos: MTPoint; var vel: MTPoint }
    private struct MTTouch {
        var frame: Int32
        var timestamp: Double
        var identifier: Int32, state: Int32, fingerID: Int32, handID: Int32
        var normalized: MTVector
        var size: Float
        var zero1: Int32
        var angle: Float, majorAxis: Float, minorAxis: Float
        var mm: MTVector
        var zero2: (Int32, Int32)
        var density: Float
    }

    private typealias Callback = @convention(c) (UnsafeMutableRawPointer?, UnsafeMutableRawPointer?, Int32, Double, Int32) -> Int32
    private typealias CreateList = @convention(c) () -> Unmanaged<CFArray>?
    private typealias Register = @convention(c) (UnsafeMutableRawPointer?, Callback) -> Void
    private typealias Start = @convention(c) (UnsafeMutableRawPointer?, Int32) -> Void
    private typealias Stop = @convention(c) (UnsafeMutableRawPointer?) -> Void
    private typealias GetFamily = @convention(c) (UnsafeMutableRawPointer?, UnsafeMutablePointer<Int32>) -> Int32

    /// Called on the MultitouchSupport thread for every frame of the remote's touch surface.
    static var onFrame: ((TouchFrame) -> Void)?

    private let createList: CreateList
    private let register: Register
    private let unregister: Register
    private let start: Start
    private let stop: Stop
    private let getFamily: GetFamily
    private var devices: [UnsafeMutableRawPointer] = []
    private var list: CFArray?

    init?() {
        guard let lib = dlopen("/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport", RTLD_NOW),
              let a = dlsym(lib, "MTDeviceCreateList"), let b = dlsym(lib, "MTRegisterContactFrameCallback"),
              let c = dlsym(lib, "MTUnregisterContactFrameCallback"), let d = dlsym(lib, "MTDeviceStart"),
              let e = dlsym(lib, "MTDeviceStop"), let f = dlsym(lib, "MTDeviceGetFamilyID") else { return nil }
        createList = unsafeBitCast(a, to: CreateList.self)
        register = unsafeBitCast(b, to: Register.self)
        unregister = unsafeBitCast(c, to: Register.self)
        start = unsafeBitCast(d, to: Start.self)
        stop = unsafeBitCast(e, to: Stop.self)
        getFamily = unsafeBitCast(f, to: GetFamily.self)
    }

    private static let callback: Callback = { _, touches, count, timestamp, _ in
        guard let onFrame = TouchInput.onFrame else { return 0 }
        if count > 0, let touches {
            let t = touches.assumingMemoryBound(to: MTTouch.self).pointee
            // states 1…4 = touching; 5…7 = lifting / out of range
            let touching = t.state >= 1 && t.state <= 4
            onFrame(TouchFrame(touching: touching, x: t.normalized.pos.x, y: t.normalized.pos.y,
                               size: t.size, timestamp: timestamp))
        } else {
            onFrame(TouchFrame(touching: false, x: 0, y: 0, size: 0, timestamp: timestamp))
        }
        return 0
    }

    /// (Re)attach to the remote's touch surface. Call again after the remote reconnects.
    @discardableResult
    func attach() -> Bool {
        detach()
        guard let array = createList()?.takeRetainedValue() else { return false }
        list = array
        for i in 0..<CFArrayGetCount(array) {
            guard let raw = CFArrayGetValueAtIndex(array, i) else { continue }
            let device = UnsafeMutableRawPointer(mutating: raw)
            var family: Int32 = 0
            _ = getFamily(device, &family)
            guard family == Self.siriRemoteFamily else { continue }
            register(device, Self.callback)
            start(device, 0)
            devices.append(device)
        }
        Log.info("touch: attached to \(devices.count) remote touch surface(s)")
        return !devices.isEmpty
    }

    func detach() {
        for device in devices {
            unregister(device, Self.callback)
            stop(device)
        }
        devices.removeAll()
        list = nil
    }

    var isAttached: Bool { !devices.isEmpty }
}
