import Foundation

/// One thing a button can do.
indirect enum Action: Codable, Equatable {
    case none
    case key(String)                 // "cmd+shift+4", "return", "left"
    case media(String)               // playPause, next, previous, volumeUp, volumeDown, mute, brightnessUp, brightnessDown
    case openApp(String)             // bundle id or .app path
    case shell(String)               // run with /bin/zsh -lc
    case text(String)                // type literal text
    case macro([Action])             // sequence
    case delay(Int)                  // ms, inside a macro
    case pushToTalk                  // hold-to-talk (Siri key)
    case touchMode(String)           // cursor | scroll | swipe | off | next
    case click(String)               // left | right | middle — mouse click at the cursor
    case openURL(String)             // https://… or any URL scheme
    case runMacro(String)            // named macro from `macros`
    case openRemoteVoice             // show RemoteVoice's settings window
    case emojiWheel                  // hold: show the emoji wheel, steer on the touch surface, release types

    private enum CodingKeys: String, CodingKey { case type, keys, key, app, command, text, steps, ms, mode, button, url, name }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        switch try c.decode(String.self, forKey: .type) {
        case "none": self = .none
        case "key": self = .key(try c.decode(String.self, forKey: .keys))
        case "media": self = .media(try c.decode(String.self, forKey: .key))
        case "openApp": self = .openApp(try c.decode(String.self, forKey: .app))
        case "shell": self = .shell(try c.decode(String.self, forKey: .command))
        case "text": self = .text(try c.decode(String.self, forKey: .text))
        case "macro": self = .macro(try c.decode([Action].self, forKey: .steps))
        case "delay": self = .delay(try c.decode(Int.self, forKey: .ms))
        case "pushToTalk": self = .pushToTalk
        case "touchMode": self = .touchMode(try c.decode(String.self, forKey: .mode))
        case "click": self = .click(try c.decodeIfPresent(String.self, forKey: .button) ?? "left")
        case "openURL": self = .openURL(try c.decode(String.self, forKey: .url))
        case "runMacro": self = .runMacro(try c.decode(String.self, forKey: .name))
        case "openRemoteVoice": self = .openRemoteVoice
        case "emojiWheel": self = .emojiWheel
        case let other:
            throw DecodingError.dataCorruptedError(forKey: .type, in: c, debugDescription: "unknown action type \(other)")
        }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .none: try c.encode("none", forKey: .type)
        case .key(let k): try c.encode("key", forKey: .type); try c.encode(k, forKey: .keys)
        case .media(let k): try c.encode("media", forKey: .type); try c.encode(k, forKey: .key)
        case .openApp(let a): try c.encode("openApp", forKey: .type); try c.encode(a, forKey: .app)
        case .shell(let s): try c.encode("shell", forKey: .type); try c.encode(s, forKey: .command)
        case .text(let t): try c.encode("text", forKey: .type); try c.encode(t, forKey: .text)
        case .macro(let s): try c.encode("macro", forKey: .type); try c.encode(s, forKey: .steps)
        case .delay(let ms): try c.encode("delay", forKey: .type); try c.encode(ms, forKey: .ms)
        case .pushToTalk: try c.encode("pushToTalk", forKey: .type)
        case .touchMode(let m): try c.encode("touchMode", forKey: .type); try c.encode(m, forKey: .mode)
        case .click(let b): try c.encode("click", forKey: .type); try c.encode(b, forKey: .button)
        case .openURL(let u): try c.encode("openURL", forKey: .type); try c.encode(u, forKey: .url)
        case .runMacro(let n): try c.encode("runMacro", forKey: .type); try c.encode(n, forKey: .name)
        case .openRemoteVoice: try c.encode("openRemoteVoice", forKey: .type)
        case .emojiWheel: try c.encode("emojiWheel", forKey: .type)
        }
    }
}

/// What a single button does for each gesture.
struct ButtonBinding: Codable, Equatable {
    var tap: Action?
    var doubleTap: Action?
    var hold: Action?
    /// Re-fire `tap` while held (arrows, volume). Disables doubleTap/hold for this button.
    var `repeat`: Bool?
}

/// A named sequence of actions. `id` keeps UI identity stable across renames.
struct NamedMacro: Codable, Equatable, Identifiable {
    var id = UUID()
    var name: String
    var steps: [Action]

    init(id: UUID = UUID(), name: String, steps: [Action]) {
        self.id = id
        self.name = name
        self.steps = steps
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try c.decode(String.self, forKey: .name)
        steps = try c.decodeIfPresent([Action].self, forKey: .steps) ?? []
    }
}

struct Timing: Codable, Equatable {
    var doubleTapMs = 280
    var holdMs = 450
    var repeatDelayMs = 380
    var repeatIntervalMs = 70

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        doubleTapMs = try c.decodeIfPresent(Int.self, forKey: .doubleTapMs) ?? doubleTapMs
        holdMs = try c.decodeIfPresent(Int.self, forKey: .holdMs) ?? holdMs
        repeatDelayMs = try c.decodeIfPresent(Int.self, forKey: .repeatDelayMs) ?? repeatDelayMs
        repeatIntervalMs = try c.decodeIfPresent(Int.self, forKey: .repeatIntervalMs) ?? repeatIntervalMs
    }
}

/// Touch surface behaviour.
struct TouchConfig: Codable, Equatable {
    /// cursor: drag moves the pointer, pressing the surface clicks · scroll: drag scrolls ·
    /// swipe: quick flicks run `swipe` actions · off
    var mode = "cursor"
    var cursorSpeed = 1.0          // multiplier
    var acceleration = 1.0         // 0 = linear
    var scrollSpeed = 1.0
    var naturalScroll = true       // content follows the finger
    var tapToClick = false
    var swipe: [String: Action] = [
        "up": .key("up"), "down": .key("down"), "left": .key("left"), "right": .key("right"),
    ]

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = TouchConfig()
        mode = try c.decodeIfPresent(String.self, forKey: .mode) ?? d.mode
        cursorSpeed = try c.decodeIfPresent(Double.self, forKey: .cursorSpeed) ?? d.cursorSpeed
        acceleration = try c.decodeIfPresent(Double.self, forKey: .acceleration) ?? d.acceleration
        scrollSpeed = try c.decodeIfPresent(Double.self, forKey: .scrollSpeed) ?? d.scrollSpeed
        naturalScroll = try c.decodeIfPresent(Bool.self, forKey: .naturalScroll) ?? d.naturalScroll
        tapToClick = try c.decodeIfPresent(Bool.self, forKey: .tapToClick) ?? d.tapToClick
        swipe = try c.decodeIfPresent([String: Action].self, forKey: .swipe) ?? d.swipe
    }
}

struct AppProfile: Codable, Equatable {
    var name: String?
    var buttons: [String: ButtonBinding]
    /// Optional per-app touch mode (cursor / scroll / swipe / off).
    var touchMode: String?
}

struct RemoteConfig: Codable, Equatable {
    var version = 1
    var timing = Timing()
    var touch = TouchConfig()
    /// Default mapping for every app.
    var buttons: [String: ButtonBinding]
    /// Per-app overrides keyed by bundle id (only listed buttons are overridden).
    var apps: [String: AppProfile] = [:]
    /// Named macros in user order, used through the `runMacro` action (referenced by name).
    var macros: [NamedMacro] = []
    /// Emoji on the wheel, clockwise from the top (the `emojiWheel` action).
    var emojiWheel: [String] = RemoteConfig.defaultEmojiWheel

    static let defaultEmojiWheel = ["👍", "😂", "😭", "🙏", "🎉", "❤️", "🤔", "👌"]

    func macroSteps(_ name: String) -> [Action]? { macros.first { $0.name == name }?.steps }

    static let currentVersion = 2

    init(version: Int = RemoteConfig.currentVersion, timing: Timing = Timing(), touch: TouchConfig = TouchConfig(),
         buttons: [String: ButtonBinding], apps: [String: AppProfile] = [:], macros: [NamedMacro] = []) {
        self.version = version
        self.timing = timing
        self.touch = touch
        self.buttons = buttons
        self.apps = apps
        self.macros = macros
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.decodeIfPresent(Int.self, forKey: .version) ?? 1
        timing = try c.decodeIfPresent(Timing.self, forKey: .timing) ?? Timing()
        touch = try c.decodeIfPresent(TouchConfig.self, forKey: .touch) ?? TouchConfig()
        buttons = try c.decode([String: ButtonBinding].self, forKey: .buttons)
        apps = try c.decodeIfPresent([String: AppProfile].self, forKey: .apps) ?? [:]
        if let list = try? c.decodeIfPresent([NamedMacro].self, forKey: .macros) {
            macros = list
        } else if let dict = try? c.decodeIfPresent([String: [Action]].self, forKey: .macros) {
            macros = dict.keys.sorted().map { NamedMacro(name: $0, steps: dict[$0] ?? []) }   // v2 format
        } else {
            macros = []
        }
        emojiWheel = try c.decodeIfPresent([String].self, forKey: .emojiWheel) ?? RemoteConfig.defaultEmojiWheel
        let known = Set(RemoteButton.allCases.map(\.rawValue))
        let unknown = Set(buttons.keys).union(apps.values.flatMap { $0.buttons.keys }).subtracting(known)
        if !unknown.isEmpty {
            throw DecodingError.dataCorrupted(.init(codingPath: [CodingKeys.buttons],
                debugDescription: L("未知按键名：\(unknown.sorted().joined(separator: ", "))；可用：\(known.sorted().joined(separator: ", "))")))
        }
    }

    func binding(for button: RemoteButton, bundleID: String?) -> ButtonBinding? {
        if let bundleID, let override = apps[bundleID]?.buttons[button.rawValue] { return override }
        return buttons[button.rawValue]
    }

    static let `default` = RemoteConfig(
        buttons: [
            "siri": ButtonBinding(hold: .pushToTalk),
            "up": ButtonBinding(tap: .key("up"), repeat: true),
            "down": ButtonBinding(tap: .key("down"), repeat: true),
            "left": ButtonBinding(tap: .key("left"), repeat: true),
            "right": ButtonBinding(tap: .key("right"), repeat: true),
            "select": ButtonBinding(tap: .key("return"), doubleTap: .key("space"), hold: .key("cmd+a")),
            "back": ButtonBinding(tap: .key("escape"), hold: .key("cmd+z")),
            "tv": ButtonBinding(tap: .key("ctrl+up"), doubleTap: .key("cmd+tab"), hold: .openRemoteVoice),
            "playPause": ButtonBinding(tap: .media("playPause"), doubleTap: .media("next"), hold: .media("previous")),
            "volumeUp": ButtonBinding(tap: .media("volumeUp"), repeat: true),
            "volumeDown": ButtonBinding(tap: .media("volumeDown"), repeat: true),
            "mute": ButtonBinding(tap: .media("mute")),
            "power": ButtonBinding(tap: .touchMode("next")),
        ],
        apps: [
            "com.apple.Safari": AppProfile(name: "Safari", buttons: [
                "left": ButtonBinding(tap: .key("cmd+[")),
                "right": ButtonBinding(tap: .key("cmd+]")),
                "back": ButtonBinding(tap: .key("cmd+w")),
            ]),
            "com.google.Chrome": AppProfile(name: "Chrome", buttons: [
                "left": ButtonBinding(tap: .key("cmd+[")),
                "right": ButtonBinding(tap: .key("cmd+]")),
                "back": ButtonBinding(tap: .key("cmd+w")),
            ]),
            // Claude Code in Terminal: Enter submits, Esc interrupts, Esc Esc rewinds, Shift+Tab cycles modes
            "com.apple.Terminal": AppProfile(name: "Claude Code（终端）", buttons: [
                "select": ButtonBinding(tap: .key("return"), hold: .key("shift+tab")),
                "back": ButtonBinding(tap: .key("escape"),
                                      doubleTap: .macro([.key("escape"), .delay(60), .key("escape")]),
                                      hold: .key("ctrl+c")),
                "playPause": ButtonBinding(tap: .key("shift+tab")),
            ]),
            "com.anthropic.claudefordesktop": AppProfile(name: "Claude", buttons: [
                "select": ButtonBinding(tap: .key("return"), hold: .key("shift+tab")),
                "back": ButtonBinding(tap: .key("escape"), hold: .key("cmd+n")),
                "playPause": ButtonBinding(tap: .key("shift+tab")),
            ]),
            "com.openai.codex": AppProfile(name: "ChatGPT", buttons: [
                "select": ButtonBinding(tap: .key("return")),
                "back": ButtonBinding(tap: .key("escape"), hold: .key("cmd+n")),
            ]),
            "com.microsoft.VSCode": AppProfile(name: "VS Code", buttons: [
                "left": ButtonBinding(tap: .key("ctrl+-")),
                "right": ButtonBinding(tap: .key("ctrl+shift+-")),
                "select": ButtonBinding(tap: .key("return"), doubleTap: .key("cmd+p"), hold: .key("cmd+s")),
                "back": ButtonBinding(tap: .key("escape"), hold: .key("cmd+w")),
                "playPause": ButtonBinding(tap: .key("cmd+shift+p")),
                "mute": ButtonBinding(tap: .key("ctrl+`")),
            ]),
        ],
        macros: [
            NamedMacro(name: "打开 Claude 网页", steps: [.openURL("https://claude.ai")]),
            NamedMacro(name: "全选并复制", steps: [.key("cmd+a"), .delay(80), .key("cmd+c")]),
        ]
    )
}

/// Loads ~/Library/Application Support/RemoteVoice/config.json, writes the default on first run,
/// and hot-reloads on change.
final class ConfigStore {
    static let defaultDirectory = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/RemoteVoice")
    /// The app's store; tests create stores on a temporary directory instead.
    let directory: URL
    var url: URL { directory.appendingPathComponent("config.json") }

    init(directory: URL = ConfigStore.defaultDirectory) { self.directory = directory }

    private(set) var config = RemoteConfig.default
    private(set) var lastError: String?
    var onChange: ((RemoteConfig) -> Void)?
    private var watcher: DispatchSourceFileSystemObject?

    func load() {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        if !FileManager.default.fileExists(atPath: url.path) { writeDefault() }
        do {
            let data = try Data(contentsOf: url)
            var loaded = try JSONDecoder().decode(RemoteConfig.self, from: data)
            if loaded.version < RemoteConfig.currentVersion {
                // add new default app profiles / macros without touching the user's own entries
                for (id, profile) in RemoteConfig.default.apps where loaded.apps[id] == nil { loaded.apps[id] = profile }
                for m in RemoteConfig.default.macros where !loaded.macros.contains(where: { $0.name == m.name }) {
                    loaded.macros.append(m)
                }
                loaded.version = RemoteConfig.currentVersion
                try? data.write(to: directory.appendingPathComponent("config.backup-v\(RemoteConfig.currentVersion - 1).json"))
                save(loaded)
                Log.info("config migrated to v\(RemoteConfig.currentVersion)")
            }
            config = loaded
            lastError = nil
            Log.info("config loaded (\(config.buttons.count) buttons, \(config.apps.count) app profiles)")
        } catch {
            lastError = L("配置文件有误，继续使用上一份：\(error.localizedDescription)")
            Log.info("config error: \(error)")
        }
        onChange?(config)
        watch()
    }

    /// Docs/screenshot mode: use an in-memory config and never touch the user's file.
    private(set) var readOnly = false
    func useInMemory(_ config: RemoteConfig) {
        readOnly = true
        watcher?.cancel()
        self.config = config
        onChange?(config)
    }

    func writeDefault() { save(RemoteConfig.default) }

    /// Write a config (from the settings window); the file watcher then reloads it into the engine.
    func save(_ config: RemoteConfig) {
        guard !readOnly else { return }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        do {
            try encoder.encode(config).write(to: url, options: .atomic)
        } catch {
            Log.info("config save failed: \(error)")
        }
    }

    /// Editors save atomically (rename), so re-arm the watcher after every event.
    private func watch() {
        watcher?.cancel()
        let fd = open(url.path, O_EVTONLY)
        guard fd >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .rename, .delete], queue: .main)
        source.setEventHandler { [weak self] in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { self?.load() }
        }
        source.setCancelHandler { close(fd) }
        source.resume()
        watcher = source
    }
}
