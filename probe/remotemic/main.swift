// remotemic: Siri Remote (A2854) push-to-talk with the REMOTE's microphone.
//   hold Siri key → Fn down (Doubao IME starts voice input) + remote voice (HCI/Opus) → virtual mic
//   release       → short tail → Fn up
// GPL-3.0-only (uses SayAll's voice parser).
// Build: swiftc -O main.swift AppleRemoteXPCVoiceParser.swift -o remotemic
// Run from outside ~/Documents (authd must be able to read the binary): ./remotemic [seconds] [deviceUID]
import AVFoundation
import ApplicationServices
import CoreAudio
import Foundation
import IOKit.hid
import Security
import XPC

setvbuf(stdout, nil, _IOLBF, 0)
let t0 = Date()
func log(_ s: String) { print(String(format: "%7.3f ", Date().timeIntervalSince(t0)) + s) }

let runSeconds = CommandLine.arguments.count > 1 ? Double(CommandLine.arguments[1]) ?? 600 : 600
let deviceUID = CommandLine.arguments.count > 2 ? CommandLine.arguments[2] : "MiRemoteV2ch_UID"
let q = DispatchQueue(label: "remotemic") // all mutable state lives on this queue

// MARK: - Opus
typealias OpusCreate = @convention(c) (Int32, Int32, UnsafeMutablePointer<Int32>) -> OpaquePointer?
typealias OpusDecode = @convention(c) (OpaquePointer?, UnsafePointer<UInt8>?, Int32, UnsafeMutablePointer<Int16>, Int32, Int32) -> Int32
let opusPaths: [String] = ["/opt/homebrew/opt/opus/lib/libopus.0.dylib", "/usr/local/opt/opus/lib/libopus.0.dylib"]
guard let opusLib = opusPaths.compactMap({ dlopen($0, RTLD_NOW) }).first,
      let cSym = dlsym(opusLib, "opus_decoder_create"), let dSym = dlsym(opusLib, "opus_decode")
else { log("libopus not found (brew install opus)"); exit(1) }
let opusDecode = unsafeBitCast(dSym, to: OpusDecode.self)
var opusErr: Int32 = 0
let opus = unsafeBitCast(cSym, to: OpusCreate.self)(16_000, 1, &opusErr)

// MARK: - Virtual mic output (AVAudioEngine → loopback device)
func deviceID(forUID uid: String) -> AudioDeviceID? {
    var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyTranslateUIDToDevice,
                                          mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    var cfUID = uid as CFString
    var id = AudioDeviceID(0)
    var size = UInt32(MemoryLayout<AudioDeviceID>.size)
    let st = withUnsafePointer(to: &cfUID) {
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr,
                                   UInt32(MemoryLayout<CFString>.size), $0, &size, &id)
    }
    return st == noErr && id != 0 ? id : nil
}

let engine = AVAudioEngine()
let player = AVAudioPlayerNode()
let voiceFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 1, interleaved: false)!
guard let outID = deviceID(forUID: deviceUID) else { log("virtual mic device \(deviceUID) not found"); exit(1) }
do {
    var dev = outID
    let st = AudioUnitSetProperty(engine.outputNode.audioUnit!, kAudioOutputUnitProperty_CurrentDevice,
                                  kAudioUnitScope_Global, 0, &dev, UInt32(MemoryLayout<AudioDeviceID>.size))
    guard st == noErr else { log("cannot route engine to \(deviceUID): \(st)"); exit(1) }
    engine.attach(player)
    engine.connect(player, to: engine.mainMixerNode, format: voiceFormat)
    try engine.start()
    player.play()
    log("virtual mic output → \(deviceUID) (device \(outID))")
} catch { log("engine start failed: \(error)"); exit(1) }

func play(_ samples: ArraySlice<Int16>) {
    guard !samples.isEmpty, let buf = AVAudioPCMBuffer(pcmFormat: voiceFormat, frameCapacity: AVAudioFrameCount(samples.count)) else { return }
    buf.frameLength = AVAudioFrameCount(samples.count)
    let dst = buf.floatChannelData![0]
    for (i, s) in samples.enumerated() { dst[i] = Float(s) / 32768 }
    player.scheduleBuffer(buf, completionHandler: nil)
}

// MARK: - Push-to-talk state (on q)
var held = false
var gateOpenUntil = Date.distantPast // tail after release
var preRoll: [Int16] = []            // last ~240 ms before the HID press arrives
let preRollMax = 16_000 * 240 / 1000
let tailSeconds = 0.35
var sessionPackets = 0, sessionSkipFrames = 0
var fnDown = false, pttGeneration = 0

func postFn(_ down: Bool) {
    guard down != fnDown, let ev = CGEvent(keyboardEventSource: CGEventSource(stateID: .hidSystemState), virtualKey: 63, keyDown: down) else { return }
    ev.type = .flagsChanged
    ev.flags = down ? .maskSecondaryFn : []
    ev.post(tap: .cghidEventTap)
    fnDown = down
}

func onVoicePCM(_ pcm: [Int16]) {
    let gateOpen = held || Date() < gateOpenUntil
    if gateOpen {
        if sessionSkipFrames > 0 { sessionSkipFrames -= 1; return } // drop the first frame (click)
        sessionPackets += 1
        play(pcm[...])
    } else {
        preRoll.append(contentsOf: pcm)
        if preRoll.count > preRollMax { preRoll.removeFirst(preRoll.count - preRollMax) }
    }
}

func sirikey(_ down: Bool) {
    if down {
        guard !held else { return }
        held = true
        pttGeneration += 1
        sessionPackets = 0
        sessionSkipFrames = preRoll.isEmpty ? 1 : 0
        play(preRoll[...]); preRoll.removeAll()
        postFn(true)
        log("Siri ↓  Fn ↓  (streaming remote mic)")
        let gen = pttGeneration
        q.asyncAfter(deadline: .now() + 60) { if held && gen == pttGeneration { log("watchdog release"); sirikey(false) } }
    } else {
        guard held else { return }
        held = false
        gateOpenUntil = Date().addingTimeInterval(tailSeconds)
        let gen = pttGeneration
        q.asyncAfter(deadline: .now() + tailSeconds) {
            guard gen == pttGeneration, !held else { return }
            postFn(false)
            log("Siri ↑  Fn ↑  (\(sessionPackets) voice packets ≈ \(String(format: "%.1f", Double(sessionPackets) * 0.02)) s)")
        }
    }
}

// MARK: - HID (Siri key)
let hid = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
IOHIDManagerSetDeviceMatching(hid, [kIOHIDVendorIDKey: 0x004C, kIOHIDProductIDKey: 0x0315,
                                    kIOHIDPrimaryUsagePageKey: 0x0C, kIOHIDPrimaryUsageKey: 0x01] as CFDictionary)
IOHIDManagerRegisterInputValueCallback(hid, { _, _, _, value in
    let el = IOHIDValueGetElement(value)
    guard IOHIDElementGetUsagePage(el) == 0x0C, IOHIDElementGetUsage(el) == 0x04 else { return }
    let down = IOHIDValueGetIntegerValue(value) != 0
    q.async { sirikey(down) }
}, nil)
IOHIDManagerRegisterDeviceRemovalCallback(hid, { _, _, _, _ in q.async { log("remote disconnected"); sirikey(false) } }, nil)
IOHIDManagerScheduleWithRunLoop(hid, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
let hidRC = IOHIDManagerOpen(hid, IOOptionBits(kIOHIDOptionsTypeNone))
log("HID open: \(hidRC == kIOReturnSuccess ? "ok" : String(format: "0x%08x", UInt32(bitPattern: hidRC)))  post-event access: \(CGPreflightPostEventAccess())")

// MARK: - BTPacketLogger (remote voice)
var parser = AppleRemoteXPCVoiceParser()
var authorization: AuthorizationRef?
var conn: xpc_connection_t!
var streamReady = false

func send(_ msg: xpc_object_t) {
    xpc_connection_send_message_with_reply(conn, msg, q) { handle($0, fromConnection: false) }
}

func sendAuthorization(_ auth: AuthorizationRef) {
    var ext = AuthorizationExternalForm()
    guard AuthorizationMakeExternalForm(auth, &ext) == errAuthorizationSuccess else { log("external form failed"); return }
    let msg = xpc_dictionary_create_empty()
    withUnsafePointer(to: &ext) { xpc_dictionary_set_data(msg, "Authentication", $0, MemoryLayout<AuthorizationExternalForm>.size) }
    send(msg)
}

func requestAuthorization() { // main thread
    var auth: AuthorizationRef?
    guard AuthorizationCreate(nil, nil, [], &auth) == errAuthorizationSuccess, let auth else { log("AuthorizationCreate failed"); return }
    let st = "com.apple.PacketLogger.HCI".withCString { name -> OSStatus in
        var item = AuthorizationItem(name: name, valueLength: 0, value: nil, flags: 0)
        return withUnsafeMutablePointer(to: &item) { p in
            var rights = AuthorizationRights(count: 1, items: p)
            return AuthorizationCopyRights(auth, &rights, nil, [.interactionAllowed, .extendRights, .preAuthorize], nil)
        }
    }
    guard st == errAuthorizationSuccess else { log("authorization failed: \(st)"); return }
    q.async { authorization = auth; sendAuthorization(auth); log("authorization sent — confirm the password dialog if it appears") }
}

func handle(_ obj: xpc_object_t, fromConnection: Bool) {
    let type = xpc_get_type(obj)
    if type == XPC_TYPE_ERROR {
        guard fromConnection else { return } // reply errors are expected after authorization
        log("packet logger connection lost — reconnecting")
        streamReady = false
        xpc_connection_cancel(conn)
        q.asyncAfter(deadline: .now() + 1) { connect() }
        return
    }
    guard type == XPC_TYPE_DICTIONARY else { return }
    if let ra = xpc_dictionary_get_value(obj, "RequiresAuth") {
        if xpc_bool_get_value(ra) {
            if let authorization { sendAuthorization(authorization) } else { DispatchQueue.main.async { requestAuthorization() } }
        }
        return
    }
    var len = 0
    guard let p = xpc_dictionary_get_data(obj, "packet", &len), len > 0 else { return }
    if !streamReady { streamReady = true; log("✅ remote mic stream ready — hold the Siri key and speak") }
    for packet in parser.ingestXPCPacket(Data(bytes: p, count: len)) {
        var out = [Int16](repeating: 0, count: 5760)
        let n = packet.withUnsafeBytes { opusDecode(opus, $0.bindMemory(to: UInt8.self).baseAddress, Int32(packet.count), &out, 5760, 0) }
        if n > 0 { onVoicePCM(Array(out[0..<Int(n)])) }
    }
}

func connect() {
    conn = xpc_connection_create_mach_service("com.apple.bluetooth.BTPacketLogger", q, UInt64(XPC_CONNECTION_MACH_SERVICE_PRIVILEGED))
    xpc_connection_set_event_handler(conn) { handle($0, fromConnection: true) }
    xpc_connection_activate(conn)
    send(xpc_dictionary_create_empty())
}

q.async { connect() }
log("connecting to Bluetooth packet logger…")

// MARK: - Shutdown
func shutdown() {
    q.sync {
        postFn(false)
        if let conn { xpc_connection_cancel(conn) }
        if let authorization { AuthorizationFree(authorization, [.destroyRights]) }
    }
    log("bye")
    exit(0)
}
for sig in [SIGINT, SIGTERM] {
    signal(sig, SIG_IGN)
    let s = DispatchSource.makeSignalSource(signal: sig, queue: .main)
    s.setEventHandler { shutdown() }
    s.resume()
    _ = Unmanaged.passRetained(s)
}
DispatchQueue.main.asyncAfter(deadline: .now() + runSeconds) { shutdown() }
CFRunLoopRun()
