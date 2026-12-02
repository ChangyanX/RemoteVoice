// hciprobe: minimal test — can we get the Siri Remote's voice (Opus over BLE ATT notifications)
// from macOS's private BTPacketLogger XPC service?  GPL-3.0-only (uses SayAll's parser).
// Build: swiftc -O main.swift AppleRemoteXPCVoiceParser.swift -o hciprobe
// Run:   ./hciprobe [seconds] [out.wav]
// Raw Bluetooth packets are only parsed in memory; nothing but decoded voice is written to disk.
import Foundation
import Security
import XPC

setvbuf(stdout, nil, _IOLBF, 0)
let t0 = Date()
var quietCount = 0
func log(_ s: String, quiet: Bool = false) {
    if quiet { quietCount += 1; if quietCount > 20 { return } }
    print(String(format: "%7.3f ", Date().timeIntervalSince(t0)) + s) }

let seconds = CommandLine.arguments.count > 1 ? Double(CommandLine.arguments[1]) ?? 60 : 60
let outPath = CommandLine.arguments.count > 2 ? CommandLine.arguments[2] : "voice.wav"
let queue = DispatchQueue(label: "hciprobe")

// MARK: Opus (libopus via dlopen)
typealias OpusCreate = @convention(c) (Int32, Int32, UnsafeMutablePointer<Int32>) -> OpaquePointer?
typealias OpusDecode = @convention(c) (OpaquePointer?, UnsafePointer<UInt8>?, Int32, UnsafeMutablePointer<Int16>, Int32, Int32) -> Int32
let opusPaths: [String] = ["/opt/homebrew/opt/opus/lib/libopus.0.dylib", "/usr/local/opt/opus/lib/libopus.0.dylib"]
let opusLib = opusPaths.compactMap { dlopen($0, RTLD_NOW) }.first
guard let opusLib,
      let createSym = dlsym(opusLib, "opus_decoder_create"),
      let decodeSym = dlsym(opusLib, "opus_decode") else { log("libopus not found"); exit(1) }
let opusCreate = unsafeBitCast(createSym, to: OpusCreate.self)
let opusDecode = unsafeBitCast(decodeSym, to: OpusDecode.self)
var opusErr: Int32 = 0
let decoder = opusCreate(16_000, 1, &opusErr)
guard opusErr == 0 else { log("opus_decoder_create failed \(opusErr)"); exit(1) }

var pcm: [Int16] = []
var decodeErrors = 0
func decode(_ packet: Data) {
    var out = [Int16](repeating: 0, count: 5760)
    let n = packet.withUnsafeBytes { raw in
        opusDecode(decoder, raw.bindMemory(to: UInt8.self).baseAddress, Int32(packet.count), &out, 5760, 0)
    }
    if n > 0 { pcm.append(contentsOf: out[0..<Int(n)]) } else { decodeErrors += 1 }
}

func writeWAV() {
    var d = Data()
    func u32(_ v: UInt32) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
    func u16(_ v: UInt16) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
    let bytes = UInt32(pcm.count * 2)
    d.append(contentsOf: "RIFF".utf8); u32(36 + bytes); d.append(contentsOf: "WAVEfmt ".utf8)
    u32(16); u16(1); u16(1); u32(16_000); u32(32_000); u16(2); u16(16)
    d.append(contentsOf: "data".utf8); u32(bytes)
    pcm.withUnsafeBytes { d.append(contentsOf: $0) }
    try? d.write(to: URL(fileURLWithPath: outPath))
    log(String(format: "wrote %@: %.2f s of audio", outPath, Double(pcm.count) / 16_000))
}

// MARK: BTPacketLogger XPC
var parser = AppleRemoteXPCVoiceParser()
var blobs = 0, voicePackets = 0
var firstBlobKinds: [String: Int] = [:]
var authorization: AuthorizationRef?

var conn: xpc_connection_t!
var reconnects = 0

func connect() {
    conn = xpc_connection_create_mach_service("com.apple.bluetooth.BTPacketLogger", queue,
                                              UInt64(XPC_CONNECTION_MACH_SERVICE_PRIVILEGED))
    xpc_connection_set_event_handler(conn) { handle($0, fromConnection: true) }
    xpc_connection_activate(conn)
    send(xpc_dictionary_create_empty())
}

func sendAuthorization(_ auth: AuthorizationRef) {
    var ext = AuthorizationExternalForm()
    guard AuthorizationMakeExternalForm(auth, &ext) == errAuthorizationSuccess else { log("external form failed"); return }
    let msg = xpc_dictionary_create_empty()
    withUnsafePointer(to: &ext) { xpc_dictionary_set_data(msg, "Authentication", $0, MemoryLayout<AuthorizationExternalForm>.size) }
    send(msg)
    log("authorization sent")
}

func requestAuthorization() {
    log("service requires authorization → asking macOS (admin password dialog may appear)")
    var auth: AuthorizationRef?
    let cs = AuthorizationCreate(nil, nil, [], &auth); guard cs == errAuthorizationSuccess, let auth else { log("status \(cs)")
        log("AuthorizationCreate failed"); return
    }
    let status = "com.apple.PacketLogger.HCI".withCString { name -> OSStatus in
        var item = AuthorizationItem(name: name, valueLength: 0, value: nil, flags: 0)
        return withUnsafeMutablePointer(to: &item) { p in
            var rights = AuthorizationRights(count: 1, items: p)
            return AuthorizationCopyRights(auth, &rights, nil, [.interactionAllowed, .extendRights, .preAuthorize], nil)
        }
    }
    guard status == errAuthorizationSuccess else { log("authorization denied/failed: \(status)"); return }
    authorization = auth
    queue.async { sendAuthorization(auth) }
}

func handle(_ obj: xpc_object_t, fromConnection: Bool) {
    let type = xpc_get_type(obj)
    if type == XPC_TYPE_ERROR {
        log("XPC error (\(fromConnection ? "connection" : "reply")): \(xpc_dictionary_get_string(obj, XPC_ERROR_KEY_DESCRIPTION).map { String(cString: $0) } ?? "?")")
        if fromConnection, reconnects < 5 {
            reconnects += 1
            log("reconnecting (#\(reconnects))")
            xpc_connection_cancel(conn)
            queue.asyncAfter(deadline: .now() + 0.5) { connect() }
        }
        return
    }
    log("message from \(fromConnection ? "connection" : "reply"), keys=\(xpc_dictionary_get_count(obj))", quiet: true)
    guard type == XPC_TYPE_DICTIONARY else { return }
    if let ra = xpc_dictionary_get_value(obj, "RequiresAuth") {
        let needs = xpc_bool_get_value(ra)
        log("RequiresAuth = \(needs)")
        if needs {
            if let authorization { sendAuthorization(authorization) }
            else { DispatchQueue.main.async { requestAuthorization() } }
        }
        return
    }
    var len = 0
    guard let p = xpc_dictionary_get_data(obj, "packet", &len), len > 0 else {
        if xpc_dictionary_get_count(obj) > 0 { log("other message, keys=\(xpc_dictionary_get_count(obj))") }
        return
    }
    let blob = Data(bytes: p, count: len)
    blobs += 1
    // Shape statistics only (record type byte), never the payload.
    let kind = blob.count >= 13 ? String(format: "rec%02X", blob[12]) : String(format: "raw%02X", blob.first ?? 0)
    firstBlobKinds[kind, default: 0] += 1
    if blobs == 1 { log("first packet received (len \(len))") }
    if String(decoding: blob, as: UTF8.self).contains("Bluetooth Profile Required") {
        log("service says: Bluetooth Profile Required (needs debug profile / HCI trace plist)")
    }
    for opus in parser.ingestXPCPacket(blob) {
        voicePackets += 1
        if voicePackets == 1 { log("🎤 first voice packet!") }
        decode(opus)
    }
}

func send(_ msg: xpc_object_t) {
    xpc_connection_send_message_with_reply(conn, msg, queue) { handle($0, fromConnection: false) }
}

connect()
log("connected; hold the Siri button and speak (\(Int(seconds)) s window)")

let timer = DispatchSource.makeTimerSource(queue: queue)
timer.schedule(deadline: .now() + 5, repeating: 5)
timer.setEventHandler {
    log("blobs=\(blobs) kinds=\(firstBlobKinds) voicePackets=\(voicePackets) decodeErrors=\(decodeErrors) stats=\(parser.statistics)")
}
timer.resume()

queue.asyncAfter(deadline: .now() + seconds) {
    xpc_connection_cancel(conn)
    if let authorization { AuthorizationFree(authorization, [.destroyRights]) }
    log("final: blobs=\(blobs) voicePackets=\(voicePackets) decodeErrors=\(decodeErrors)")
    if !pcm.isEmpty { writeWAV() }
    exit(0)
}
dispatchMain()
