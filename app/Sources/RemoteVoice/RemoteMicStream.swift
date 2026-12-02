import Foundation
import Security
import XPC

/// Receives the Siri Remote's voice through macOS's private BTPacketLogger XPC service.
/// Requires: Apple's "Bluetooth Logging for macOS" profile installed, and the `com.apple.PacketLogger.HCI`
/// authorization right. Raw packets are parsed in memory only; nothing but decoded PCM leaves this class.
final class RemoteMicStream {
    enum State: Equatable {
        case idle
        case connecting
        case authorizing
        case waitingForData   // authorized, live logging starting (~10 s)
        case ready
        case failed(String)
    }

    /// Called on `queue` with decoded 16 kHz mono PCM for every voice frame.
    var onPCM: (([Int16]) -> Void)?
    var onStateChange: ((State) -> Void)?

    let queue: DispatchQueue
    private(set) var state: State = .idle { didSet { if state != oldValue { onStateChange?(state) } } }
    private var connection: xpc_connection_t?
    private var authorization: AuthorizationRef?
    private var parser = AppleRemoteXPCVoiceParser()
    private let decoder = OpusDecoder()
    private var reconnectAttempts = 0
    /// Authorizations sent since the stream last became ready; stops a reject → resend loop.
    private var authAttempts = 0
    private var generation = 0

    init(queue: DispatchQueue) {
        self.queue = queue
    }

    func start() {
        queue.async { [self] in
            guard decoder != nil else {
                state = .failed(L("缺少 libopus（brew install opus）"))
                return
            }
            connect()
        }
    }

    func restart() {
        queue.async { [self] in
            disconnect()
            reconnectAttempts = 0
            authAttempts = 0
            connect()
        }
    }

    func stop() {
        queue.sync { disconnect(); state = .idle }
        if let authorization { AuthorizationFree(authorization, [.destroyRights]) }
        authorization = nil
    }

    // MARK: - Connection (on queue)

    private func connect() {
        generation += 1
        let gen = generation
        parser.reset()
        state = .connecting
        let conn = xpc_connection_create_mach_service("com.apple.bluetooth.BTPacketLogger", queue,
                                                      UInt64(XPC_CONNECTION_MACH_SERVICE_PRIVILEGED))
        connection = conn
        xpc_connection_set_event_handler(conn) { [weak self] in self?.handle($0, fromConnection: true, generation: gen) }
        xpc_connection_activate(conn)
        send(xpc_dictionary_create_empty(), generation: gen)
        Log.info("mic stream: connecting")
        queue.asyncAfter(deadline: .now() + 45) { [weak self] in
            guard let self, self.generation == gen else { return }
            if self.state == .waitingForData || self.state == .connecting {
                Log.info("mic stream: no data after 45 s")
                self.state = .failed(L("没有收到蓝牙数据：检查蓝牙调试描述文件是否已安装"))
            }
        }
    }

    private func disconnect() {
        generation += 1
        if let connection { xpc_connection_cancel(connection) }
        connection = nil
    }

    private func send(_ message: xpc_object_t, generation gen: Int) {
        guard let connection else { return }
        xpc_connection_send_message_with_reply(connection, message, queue) { [weak self] in
            self?.handle($0, fromConnection: false, generation: gen)
        }
    }

    private func sendAuthorization(_ auth: AuthorizationRef, generation gen: Int) {
        var ext = AuthorizationExternalForm()
        guard AuthorizationMakeExternalForm(auth, &ext) == errAuthorizationSuccess else {
            state = .failed(L("授权失败（external form）"))
            return
        }
        let message = xpc_dictionary_create_empty()
        withUnsafePointer(to: &ext) {
            xpc_dictionary_set_data(message, "Authentication", $0, MemoryLayout<AuthorizationExternalForm>.size)
        }
        send(message, generation: gen)
        state = .waitingForData
        Log.info("mic stream: authorization sent")
    }

    /// Must run on the main thread: AuthorizationCopyRights hangs when called from a background queue.
    private func requestAuthorization(generation gen: Int) {
        state = .authorizing
        DispatchQueue.main.async { [weak self] in
            var auth: AuthorizationRef?
            var status = AuthorizationCreate(nil, nil, [], &auth)
            if status == errAuthorizationSuccess, let auth {
                status = "com.apple.PacketLogger.HCI".withCString { name -> OSStatus in
                    var item = AuthorizationItem(name: name, valueLength: 0, value: nil, flags: 0)
                    return withUnsafeMutablePointer(to: &item) { p in
                        var rights = AuthorizationRights(count: 1, items: p)
                        return AuthorizationCopyRights(auth, &rights, nil,
                                                       [.interactionAllowed, .extendRights, .preAuthorize], nil)
                    }
                }
            }
            self?.queue.async {
                guard let self, self.generation == gen else { return }
                guard status == errAuthorizationSuccess, let auth else {
                    Log.info("mic stream: authorization failed \(status)")
                    self.state = .failed(status == -60008
                        ? L("授权服务无法校验 App（App 不能放在「文稿」等受保护文件夹）")
                        : L("授权被拒绝（\(status)）"))
                    return
                }
                self.authorization = auth
                self.sendAuthorization(auth, generation: gen)
            }
        }
    }

    private func handle(_ object: xpc_object_t, fromConnection: Bool, generation gen: Int) {
        guard gen == generation else { return }
        let type = xpc_get_type(object)
        if type == XPC_TYPE_ERROR {
            // Reply errors ("interrupted") are normal right after authorization; the stream continues.
            guard fromConnection else { return }
            Log.info("mic stream: connection lost")
            disconnect()
            reconnectAttempts += 1
            let delay = min(30.0, pow(2.0, Double(reconnectAttempts)))
            state = .failed(L("连接断开，\(Int(delay)) 秒后重连"))
            queue.asyncAfter(deadline: .now() + delay) { [weak self] in self?.connect() }
            return
        }
        guard type == XPC_TYPE_DICTIONARY else { return }

        if let requiresAuth = xpc_dictionary_get_value(object, "RequiresAuth") {
            if xpc_bool_get_value(requiresAuth) {
                authAttempts += 1
                if authAttempts > 3 {
                    Log.info("mic stream: authorization rejected repeatedly, giving up")
                    disconnect()
                    state = .failed(L("蓝牙抓包授权被拒绝：请检查授权规则（app/scripts/auth-*.sh）"))
                    return
                }
                if authAttempts == 1, let authorization { sendAuthorization(authorization, generation: gen) }
                else {
                    // a cached authorization was rejected → drop it and ask macOS for a fresh one
                    if let authorization { AuthorizationFree(authorization, [.destroyRights]) }
                    authorization = nil
                    requestAuthorization(generation: gen)
                }
            }
            return
        }

        var length = 0
        guard let bytes = xpc_dictionary_get_data(object, "packet", &length), length > 0, length <= 70_000 else { return }
        let blob = Data(bytes: bytes, count: length)
        if AppleRemotePacketLoggerRecordCheck.isProfileRequired(blob) {
            Log.info("mic stream: Bluetooth Profile Required")
            state = .failed(L("需要安装苹果蓝牙调试描述文件"))
            return
        }
        if state != .ready {
            state = .ready
            reconnectAttempts = 0
            authAttempts = 0
            Log.info("mic stream: ready")
        }
        for packet in parser.ingestXPCPacket(blob) {
            if let pcm = decoder?.decode(packet) { onPCM?(pcm) }
        }
    }
}

/// The service sends a text record instead of packets when Bluetooth tracing is not enabled.
enum AppleRemotePacketLoggerRecordCheck {
    private static let marker = Data("Bluetooth Profile Required".utf8)
    static func isProfileRequired(_ blob: Data) -> Bool {
        blob.count < 64 && blob.range(of: marker) != nil
    }
}
