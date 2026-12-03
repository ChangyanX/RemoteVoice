import AppKit
import Carbon.HIToolbox
import IOKit.hid
import IOKit.hidsystem

/// Executes actions on the main thread by posting synthetic events (needs Accessibility permission).
final class ActionRunner {
    var pushToTalk: (Bool) -> Void = { _ in }
    var touchMode: (String) -> Void = { _ in }
    var macros: () -> [NamedMacro] = { [] }
    var openRemoteVoice: () -> Void = {}
    private var macroDepth = 0

    func perform(_ action: Action) {
        switch action {
        case .none, .delay: break
        case .key(let combo):
            guard let parsed = KeyCombo(combo) else { Log.info("action: bad key combo '\(combo)'"); return }
            parsed.post()
        case .media(let name):
            guard let key = MediaKey(rawValue: name) else { Log.info("action: unknown media key '\(name)'"); return }
            key.post()
        case .openApp(let app): openApp(app)
        case .shell(let command): runShell(command)
        case .text(let text): typeText(text)
        case .macro(let steps): runMacro(steps[...])
        case .pushToTalk: break // handled by GestureEngine (press/release)
        case .touchMode(let mode): touchMode(mode)
        case .click(let button): click(button)
        case .openURL(let text):
            if let url = URL(string: text.trimmingCharacters(in: .whitespaces)) { NSWorkspace.shared.open(url) }
        case .openRemoteVoice: openRemoteVoice()
        case .pasteImage(let file, let send): pasteImage(file, send: send)
        case .runMacro(let name):
            guard let steps = macros().first(where: { $0.name == name })?.steps else { Log.info("action: macro '\(name)' not found"); return }
            guard macroDepth < 4 else { Log.info("action: macro nesting too deep"); return }
            macroDepth += 1
            runMacro(steps[...])
            DispatchQueue.main.async { self.macroDepth -= 1 }
        }
    }

    private func runMacro(_ steps: ArraySlice<Action>) {
        guard let first = steps.first else { return }
        let rest = steps.dropFirst()
        if case .delay(let ms) = first {
            DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(ms)) { [weak self] in self?.runMacro(rest) }
        } else {
            perform(first)
            // a short gap so target apps see discrete events
            DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(15)) { [weak self] in self?.runMacro(rest) }
        }
    }

    private func click(_ name: String) {
        let p = CGEvent(source: nil)?.location ?? .zero
        let (down, up, button): (CGEventType, CGEventType, CGMouseButton) = switch name {
        case "right": (.rightMouseDown, .rightMouseUp, .right)
        case "middle": (.otherMouseDown, .otherMouseUp, .center)
        default: (.leftMouseDown, .leftMouseUp, .left)
        }
        for type in [down, up] {
            CGEvent(mouseEventSource: CGEventSource(stateID: .hidSystemState), mouseType: type,
                    mouseCursorPosition: p, mouseButton: button)?.post(tap: .cghidEventTap)
        }
    }

    private func openApp(_ app: String) {
        let url: URL?
        if app.hasSuffix(".app") || app.hasPrefix("/") { url = URL(fileURLWithPath: (app as NSString).expandingTildeInPath) }
        else { url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app) }
        guard let url else { Log.info("action: app not found '\(app)'"); return }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }

    private func runShell(_ command: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/zsh")
        process.arguments = ["-lc", command]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { Log.info("action: shell failed \(error)") }
    }

    /// Puts the image on the clipboard, pastes it with ⌘V (optionally presses Return to send), then puts
    /// the previous clipboard contents back.
    private func pasteImage(_ file: String, send: Bool) {
        let url = Stickers.resolve(file)
        guard let data = try? Data(contentsOf: url), let image = NSImage(data: data) else {
            Log.info("action: image not found or unreadable '\(file)'"); return
        }
        let pasteboard = NSPasteboard.general
        let saved = Stickers.snapshot(pasteboard)
        let item = NSPasteboardItem()
        // the original bytes keep GIF animation; TIFF is the fallback every app reads. No file URL:
        // some chat apps would then send a file attachment instead of an image.
        if let type = Stickers.pasteboardType(for: url) { item.setData(data, forType: type) }
        if let tiff = image.tiffRepresentation { item.setData(tiff, forType: .tiff) }
        pasteboard.clearContents()
        pasteboard.writeObjects([item])
        let ours = pasteboard.changeCount
        KeyCombo("cmd+v")?.post()
        if send {
            DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(350)) { KeyCombo("return")?.post() }
        }
        // give the target app time to read the clipboard before restoring it
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            guard pasteboard.changeCount == ours else { return }   // something else copied meanwhile
            pasteboard.clearContents()
            if !saved.isEmpty { pasteboard.writeObjects(saved) }
        }
    }

    private func typeText(_ text: String) {
        let source = CGEventSource(stateID: .hidSystemState)
        let units = Array(text.utf16)
        var i = 0
        while i < units.count {
            let chunk = Array(units[i..<min(i + 20, units.count)])
            for down in [true, false] {
                let ev = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: down)
                ev?.keyboardSetUnicodeString(stringLength: chunk.count, unicodeString: chunk)
                ev?.post(tap: .cghidEventTap)
            }
            i += 20
        }
    }
}

/// "cmd+shift+4" → key code + modifier flags.
struct KeyCombo {
    let keyCode: CGKeyCode
    let flags: CGEventFlags

    static let keyCodes: [String: Int] = [
        "a": kVK_ANSI_A, "b": kVK_ANSI_B, "c": kVK_ANSI_C, "d": kVK_ANSI_D, "e": kVK_ANSI_E, "f": kVK_ANSI_F,
        "g": kVK_ANSI_G, "h": kVK_ANSI_H, "i": kVK_ANSI_I, "j": kVK_ANSI_J, "k": kVK_ANSI_K, "l": kVK_ANSI_L,
        "m": kVK_ANSI_M, "n": kVK_ANSI_N, "o": kVK_ANSI_O, "p": kVK_ANSI_P, "q": kVK_ANSI_Q, "r": kVK_ANSI_R,
        "s": kVK_ANSI_S, "t": kVK_ANSI_T, "u": kVK_ANSI_U, "v": kVK_ANSI_V, "w": kVK_ANSI_W, "x": kVK_ANSI_X,
        "y": kVK_ANSI_Y, "z": kVK_ANSI_Z,
        "0": kVK_ANSI_0, "1": kVK_ANSI_1, "2": kVK_ANSI_2, "3": kVK_ANSI_3, "4": kVK_ANSI_4,
        "5": kVK_ANSI_5, "6": kVK_ANSI_6, "7": kVK_ANSI_7, "8": kVK_ANSI_8, "9": kVK_ANSI_9,
        "-": kVK_ANSI_Minus, "=": kVK_ANSI_Equal, "[": kVK_ANSI_LeftBracket, "]": kVK_ANSI_RightBracket,
        ";": kVK_ANSI_Semicolon, "'": kVK_ANSI_Quote, ",": kVK_ANSI_Comma, ".": kVK_ANSI_Period,
        "/": kVK_ANSI_Slash, "\\": kVK_ANSI_Backslash, "`": kVK_ANSI_Grave,
        "return": kVK_Return, "enter": kVK_Return, "tab": kVK_Tab, "space": kVK_Space, "delete": kVK_Delete,
        "backspace": kVK_Delete, "forwarddelete": kVK_ForwardDelete, "escape": kVK_Escape, "esc": kVK_Escape,
        "left": kVK_LeftArrow, "right": kVK_RightArrow, "up": kVK_UpArrow, "down": kVK_DownArrow,
        "home": kVK_Home, "end": kVK_End, "pageup": kVK_PageUp, "pagedown": kVK_PageDown,
        "f1": kVK_F1, "f2": kVK_F2, "f3": kVK_F3, "f4": kVK_F4, "f5": kVK_F5, "f6": kVK_F6, "f7": kVK_F7,
        "f8": kVK_F8, "f9": kVK_F9, "f10": kVK_F10, "f11": kVK_F11, "f12": kVK_F12, "f13": kVK_F13,
        "f14": kVK_F14, "f15": kVK_F15, "f16": kVK_F16, "f17": kVK_F17, "f18": kVK_F18, "f19": kVK_F19,
        "f20": kVK_F20,
    ]

    init?(_ text: String) {
        var flags: CGEventFlags = []
        var key: Int?
        // split on "+" but allow "+" itself? use "plus" for that; "=" key covers shift+= anyway
        for part in text.lowercased().split(separator: "+").map({ $0.trimmingCharacters(in: .whitespaces) }) {
            switch part {
            case "cmd", "command": flags.insert(.maskCommand)
            case "shift": flags.insert(.maskShift)
            case "alt", "opt", "option": flags.insert(.maskAlternate)
            case "ctrl", "control": flags.insert(.maskControl)
            case "fn": flags.insert(.maskSecondaryFn)
            default:
                guard key == nil, let code = Self.keyCodes[part] else { return nil }
                key = code
            }
        }
        guard let key else { return nil }
        keyCode = CGKeyCode(key)
        // arrows / navigation keys carry the fn+numericPad flags on real keyboards; some apps depend on it
        let arrowish: Set<Int> = [kVK_LeftArrow, kVK_RightArrow, kVK_UpArrow, kVK_DownArrow]
        self.flags = arrowish.contains(key) ? flags.union([.maskSecondaryFn, .maskNumericPad]) : flags
    }

    func post() {
        let source = CGEventSource(stateID: .hidSystemState)
        for down in [true, false] {
            let ev = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: down)
            ev?.flags = flags
            ev?.post(tap: .cghidEventTap)
        }
    }
}

/// Media / system keys sent as NX_SYSDEFINED events (what the keyboard's media keys send).
enum MediaKey: String {
    case volumeUp, volumeDown, mute, playPause, next, previous, brightnessUp, brightnessDown

    private var code: Int32 {
        switch self {
        case .volumeUp: return 0       // NX_KEYTYPE_SOUND_UP
        case .volumeDown: return 1     // NX_KEYTYPE_SOUND_DOWN
        case .brightnessUp: return 2
        case .brightnessDown: return 3
        case .mute: return 7
        case .playPause: return 16     // NX_KEYTYPE_PLAY
        case .next: return 17
        case .previous: return 18
        }
    }

    func post() {
        for down in [true, false] {
            let data1 = Int((code << 16) | ((down ? 0xA : 0xB) << 8))
            let event = NSEvent.otherEvent(with: .systemDefined, location: .zero,
                                           modifierFlags: NSEvent.ModifierFlags(rawValue: down ? 0xA00 : 0xB00),
                                           timestamp: 0, windowNumber: 0, context: nil,
                                           subtype: 8, data1: data1, data2: -1)
            event?.cgEvent?.post(tap: .cghidEventTap)
        }
    }
}

/// Stops macOS's own handling of the remote's buttons (volume, play/pause, …) by remapping them to
/// "no event" on the remote's own HID services. IOHIDManager still sees the original usages.
/// Set in-process through a long-lived IOHIDEventSystemClient (a `hidutil` child process' setting did not
/// stick on macOS 27). Re-applied on every reconnect.
enum ButtonSuppressor {
    private static let usages: [UInt64] = [
        0x0C_0000_0042, 0x0C_0000_0043, 0x0C_0000_0044, 0x0C_0000_0045, 0x0C_0000_0080,
        0x01_0000_0086, 0x0C_0000_0060, 0x0C_0000_00CD, 0x0C_0000_00E9, 0x0C_0000_00EA,
        0x0C_0000_00E2, 0x0C_0000_0004, 0x0C_0000_0030,
    ]
    /// Recreated when writes fail: after sleep/wake the old client's service handles go stale and every
    /// set returns false until a new client is made (a fresh process always worked).
    private static var client = IOHIDEventSystemClientCreateSimpleClient(kCFAllocatorDefault)

    private static func remoteServices() -> [IOHIDServiceClient] {
        let all = (IOHIDEventSystemClientCopyServices(client) as? [IOHIDServiceClient]) ?? []
        func number(_ s: IOHIDServiceClient, _ key: String) -> Int {
            (IOHIDServiceClientCopyProperty(s, key as CFString) as? NSNumber)?.intValue ?? -1
        }
        return all.filter { number($0, kIOHIDVendorIDKey) == RemoteHID.vendorID && number($0, kIOHIDProductIDKey) == RemoteHID.productID }
    }

    /// What we want; kept so the keep-alive and retries re-apply it.
    private static var desired = false
    private static var retryWork: DispatchWorkItem?
    private static var keepAlive: Timer?
    private static var lastResult = ""

    /// Apply now, retry until the remote's HID services exist and accept the mapping (they appear a moment
    /// after reconnects / bluetoothd restarts), and re-apply every 15 s so a silently dropped mapping heals.
    static func apply(_ enabled: Bool) {
        desired = enabled
        retryWork?.cancel()
        attempt(remainingRetries: 8, delay: 0.3)
        if keepAlive == nil {
            let timer = Timer(timeInterval: 15, repeats: true) { _ in _ = setMapping(desired, log: false) }
            RunLoop.main.add(timer, forMode: .common)
            keepAlive = timer
        }
    }

    private static func attempt(remainingRetries: Int, delay: Double) {
        if setMapping(desired, log: true) || remainingRetries == 0 { return }
        let work = DispatchWorkItem { attempt(remainingRetries: remainingRetries - 1, delay: min(delay * 2, 4)) }
        retryWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    /// Returns true when every remote service accepted the mapping.
    @discardableResult
    private static func setMapping(_ enabled: Bool, log: Bool) -> Bool {
        let mapping: [[String: UInt64]] = enabled
            ? usages.map { ["HIDKeyboardModifierMappingSrc": $0, "HIDKeyboardModifierMappingDst": 0x7_0000_0000] }
            : []
        func write() -> (Int, [Bool]) {
            let services = remoteServices()
            return (services.count, services.map { IOHIDServiceClientSetProperty($0, "UserKeyMapping" as CFString, mapping as CFArray) })
        }
        var (count, results) = write()
        var recreated = false
        if count > 0, results.contains(false) {
            client = IOHIDEventSystemClientCreateSimpleClient(kCFAllocatorDefault)
            (count, results) = write()
            recreated = true
        }
        let ok = count > 0 && results.allSatisfy { $0 }
        let summary = "\(enabled ? "on" : "off"): \(count) services, set=\(results)\(recreated ? " (new HID client)" : "")"
        if log || summary != lastResult { Log.info("button suppression \(summary)") }
        lastResult = summary
        return ok
    }
}
