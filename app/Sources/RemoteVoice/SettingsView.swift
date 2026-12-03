import AppKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Model

/// Working copy of the config edited by the settings window; saved (debounced) on every change.
final class SettingsModel: ObservableObject {
    @Published var config: RemoteConfig { didSet { if config != oldValue { scheduleSave() } } }
    @Published var selectedApp: String = ""          // "" = default profile
    @Published var status: [(String, String)] = []
    @Published var selection = MapSelection(button: .select, gesture: .tap)
    /// Bumped when a gesture tile is clicked: the map page scrolls down to the action editor.
    @Published var editorScrollRequest = 0

    // MARK: paired remotes (Bluetooth)
    @Published var remotes: [PairedRemote] = []
    @Published var busyRemotes: Set<String> = []
    @Published var remoteMessage: String?

    /// Bluetooth access, replaceable in tests (IOBluetooth needs the app's Bluetooth permission).
    var listRemotes: () -> [PairedRemote] = { RemoteConnection.remotes() }
    var connectRemote: (Bool, String, @escaping (Bool) -> Void) -> Void = { RemoteConnection.setConnected($0, address: $1, completion: $2) }

    func refreshRemotes() {
        let listRemotes = self.listRemotes
        DispatchQueue.global(qos: .utility).async {
            let list = listRemotes()
            DispatchQueue.main.async { if list != self.remotes { self.remotes = list } }
        }
    }

    func setRemote(_ remote: PairedRemote, connected: Bool) {
        guard !busyRemotes.contains(remote.id) else { return }
        busyRemotes.insert(remote.id)
        remoteMessage = nil
        connectRemote(connected, remote.id) { [weak self] ok in
            guard let self else { return }
            self.busyRemotes.remove(remote.id)
            if !ok {
                self.remoteMessage = connected
                    ? L("连接「\(remote.name)」失败：按一下遥控器上的任意键唤醒它再试")
                    : L("断开「\(remote.name)」失败")
            }
            self.refreshRemotes()
            self.refreshStatus()
        }
    }

    func edit(_ selection: MapSelection) {
        self.selection = selection
        editorScrollRequest += 1
    }
    @Published var page = "keys"

    var perform: (Action) -> Void = { _ in }
    var battery: () -> RemoteBattery? = { nil }
    var mappingEnabled: () -> Bool = { true }
    var setMappingEnabled: (Bool) -> Void = { _ in }

    func statusValue(_ key: String) -> String { status.first { $0.0 == key }?.1 ?? "—" }

    let store: ConfigStore
    let statusProvider: () -> [(String, String)]
    var actions: [String: () -> Void] = [:]
    private var saveWork: DispatchWorkItem?

    private var languageObserver: NSObjectProtocol?

    init(store: ConfigStore, statusProvider: @escaping () -> [(String, String)]) {
        self.store = store
        self.config = store.config
        self.statusProvider = statusProvider
        languageObserver = NotificationCenter.default.addObserver(
            forName: .appLanguageChanged, object: nil, queue: .main) { [weak self] _ in
            self?.objectWillChange.send()
            self?.refreshStatus()
        }
    }

    var language: AppLanguage {
        get { AppLanguage.current }
        set { AppLanguage.current = newValue }
    }

    func reloadFromDisk() {
        config = store.config
        refreshStatus()
    }

    func refreshStatus() { status = statusProvider() }

    /// Write a pending (debounced) change now — used before exporting.
    func flushPendingSave() {
        guard let work = saveWork, !work.isCancelled else { return }
        work.cancel()
        store.save(config)
    }

    func cancelPendingSave() { saveWork?.cancel() }

    private func scheduleSave() {
        saveWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.store.save(self.config)
        }
        saveWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: work)
    }

    // per-profile button binding access
    func binding(for button: RemoteButton) -> ButtonBinding? {
        selectedApp.isEmpty ? config.buttons[button.rawValue] : config.apps[selectedApp]?.buttons[button.rawValue]
    }

    func setBinding(_ binding: ButtonBinding?, for button: RemoteButton) {
        if selectedApp.isEmpty {
            config.buttons[button.rawValue] = binding
        } else {
            config.apps[selectedApp, default: AppProfile(buttons: [:])].buttons[button.rawValue] = binding
        }
    }

    func addApp(bundleID: String, name: String) {
        guard config.apps[bundleID] == nil else { selectedApp = bundleID; return }
        config.apps[bundleID] = AppProfile(name: name, buttons: [:])
        selectedApp = bundleID
    }

    func removeSelectedApp() {
        guard !selectedApp.isEmpty else { return }
        config.apps[selectedApp] = nil
        selectedApp = ""
    }
}

// MARK: - Labels

extension RemoteButton {
    var title: String {
        switch self {
        case .up: return L("方向 上")
        case .down: return L("方向 下")
        case .left: return L("方向 左")
        case .right: return L("方向 右")
        case .select: return L("中心键 / 按下触控板")
        case .back: return L("返回 <")
        case .tv: return "TV"
        case .playPause: return L("播放 / 暂停")
        case .volumeUp: return L("音量 +")
        case .volumeDown: return L("音量 −")
        case .mute: return L("静音")
        case .siri: return L("Siri 侧键")
        case .power: return L("电源键")
        }
    }

    static let displayOrder: [RemoteButton] = [.siri, .select, .up, .down, .left, .right, .back, .tv,
                                               .playPause, .volumeUp, .volumeDown, .mute, .power]
}

enum ActionKind: String, CaseIterable, Identifiable {
    case unset, none, key, media, openApp, openRemoteVoice, openURL, shell, text, macro, runMacro, delay, pushToTalk, touchMode, click, pasteImage
    var id: String { rawValue }
    var title: String {
        switch self {
        case .unset: return L("未设置")
        case .none: return L("无动作")
        case .key: return L("快捷键")
        case .media: return L("媒体键")
        case .openApp: return L("打开 App")
        case .openURL: return L("打开网址")
        case .openRemoteVoice: return L("打开 RemoteVoice")
        case .runMacro: return L("运行组合动作")
        case .delay: return L("等待")
        case .shell: return L("运行命令")
        case .text: return L("输入文字")
        case .macro: return L("宏（多步）")
        case .pushToTalk: return L("按住说话")
        case .touchMode: return L("触控板模式")
        case .click: return L("鼠标点击")
        case .pasteImage: return L("发送图片")
        }
    }

    init(_ action: Action?) {
        switch action {
        case nil: self = .unset
        case .none?: self = .none
        case .key?: self = .key
        case .media?: self = .media
        case .openApp?: self = .openApp
        case .shell?: self = .shell
        case .text?: self = .text
        case .macro?: self = .macro
        case .delay?: self = .delay
        case .openURL?: self = .openURL
        case .openRemoteVoice?: self = .openRemoteVoice
        case .runMacro?: self = .runMacro
        case .pushToTalk?: self = .pushToTalk
        case .touchMode?: self = .touchMode
        case .click?: self = .click
        case .pasteImage?: self = .pasteImage
        }
    }

    var defaultAction: Action? {
        switch self {
        case .unset: return nil
        case .none: return Action.none
        case .key: return .key("return")
        case .media: return .media("playPause")
        case .openApp: return .openApp("com.apple.finder")
        case .openURL: return .openURL("https://")
        case .openRemoteVoice: return .openRemoteVoice
        case .runMacro: return .runMacro("")
        case .delay: return .delay(200)
        case .shell: return .shell("")
        case .text: return .text("")
        case .macro: return .macro([.key("cmd+c"), .delay(100), .key("cmd+v")])
        case .pushToTalk: return .pushToTalk
        case .touchMode: return .touchMode("next")
        case .click: return .click("left")
        case .pasteImage: return .pasteImage(Stickers.list().first ?? "", send: false)
        }
    }
}

extension Action {
    var summary: String {
        switch self {
        case .none: return L("无动作")
        case .key(let k): return L("快捷键 \(k)")
        case .media(let m): return L("媒体键 \(m)")
        case .openApp(let a): return L("打开 \(a)")
        case .shell(let c): return L("命令 \(c)")
        case .text(let t): return L("输入「\(t)」")
        case .macro(let s): return L("宏（\(s.count) 步）")
        case .delay(let ms): return L("等待 \(ms) ms")
        case .pushToTalk: return L("按住说话")
        case .touchMode(let m): return L("触控板 \(m)")
        case .click(let b): return L("\(b) 点击")
        case .openURL(let u): return L("打开 \(u)")
        case .runMacro(let n): return L("组合动作「\(n)」")
        case .openRemoteVoice: return L("打开 RemoteVoice")
        case .pasteImage(let f, let send): return L("发送图片「\(f)」") + (send ? " ⏎" : "")
        }
    }
}

// MARK: - Root

struct SettingsView: View {
    @ObservedObject var model: SettingsModel
    private var page: String { model.page }

    private var pages: [(String, String, String)] { [
        ("keys", L("按键映射"), "keyboard"), ("macros", L("组合动作"), "square.stack.3d.up"),
        ("touch", L("触控板"), "hand.point.up.left"),
        ("status", L("状态与权限"), "checkmark.shield"),
    ] }

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Image(systemName: "appletvremote.gen4.fill").font(.system(size: 26))
                    VStack(alignment: .leading, spacing: 0) {
                        Text("RemoteVoice").font(.headline)
                        Text(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                .padding(.bottom, 16)
                ForEach(pages, id: \.0) { id, title, icon in
                    Button { model.page = id } label: {
                        Label(title, systemImage: icon)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 10).padding(.vertical, 8)
                            .background(RoundedRectangle(cornerRadius: 8).fill(page == id ? Color.accentColor.opacity(0.15) : .clear))
                            .foregroundStyle(page == id ? Color.accentColor : Color.primary)
                    }
                    .buttonStyle(.plain)
                }
                Spacer()
            }
            .padding(14)
            .frame(width: 190)
            .background(Color.secondary.opacity(0.06))
            Divider()
            Group {
                switch page {
                case "touch": TouchTab(model: model).padding(12)
                case "macros": MacrosPage(model: model)
                case "status": StatusTab(model: model).padding(12)
                default: RemoteMapPage(model: model)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(minWidth: 1180, minHeight: 760)
        .onAppear { model.refreshStatus() }
    }
}

// MARK: - Buttons

struct ButtonsTab: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Picker(L("方案"), selection: $model.selectedApp) {
                    Text(L("默认（所有 App）")).tag("")
                    ForEach(model.config.apps.keys.sorted(), id: \.self) { id in
                        Text(model.config.apps[id]?.name ?? id).tag(id)
                    }
                }
                .frame(maxWidth: 320)
                Button(L("添加 App…")) { pickApp() }
                if !model.selectedApp.isEmpty {
                    Button(L("删除此方案"), role: .destructive) { model.removeSelectedApp() }
                }
                Spacer()
            }
            if !model.selectedApp.isEmpty {
                HStack {
                    Text(L("此 App 的触控板模式"))
                    Picker("", selection: Binding(
                        get: { model.config.apps[model.selectedApp]?.touchMode ?? "" },
                        set: { model.config.apps[model.selectedApp]?.touchMode = $0.isEmpty ? nil : $0 })) {
                        Text(L("跟随全局")).tag("")
                        ForEach(TouchController.Mode.allCases, id: \.rawValue) { Text($0.title).tag($0.rawValue) }
                    }
                    .frame(width: 160)
                    Text(L("未勾选「自定义」的按键沿用默认方案")).foregroundStyle(.secondary).font(.caption)
                }
            }
            ScrollView {
                VStack(spacing: 8) {
                    ForEach(RemoteButton.displayOrder, id: \.self) { button in
                        ButtonRow(model: model, button: button)
                    }
                }
                .padding(.trailing, 8)
            }
        }
    }

    private func pickApp() {
        let panel = NSOpenPanel()
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowedContentTypes = [.application]
        panel.prompt = L("添加")
        guard panel.runModal() == .OK, let url = panel.url, let bundle = Bundle(url: url),
              let id = bundle.bundleIdentifier else { return }
        let name = FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
        model.addApp(bundleID: id, name: name)
    }
}

struct ButtonRow: View {
    @ObservedObject var model: SettingsModel
    let button: RemoteButton

    private var isOverride: Bool { !model.selectedApp.isEmpty }
    private var current: ButtonBinding? { model.binding(for: button) }

    var body: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(button.title).font(.headline)
                    Spacer()
                    if isOverride {
                        Toggle(L("自定义"), isOn: Binding(
                            get: { current != nil },
                            set: { on in model.setBinding(on ? (model.config.buttons[button.rawValue] ?? ButtonBinding()) : nil, for: button) }))
                    }
                    if current != nil || !isOverride {
                        Toggle(L("按住连发"), isOn: Binding(
                            get: { current?.repeat == true },
                            set: { var b = current ?? ButtonBinding(); b.repeat = $0 ? true : nil; model.setBinding(b, for: button) }))
                            .help(L("按住时重复执行「单击」动作（适合方向键、音量）；开启后双击/长按不生效"))
                    }
                }
                if isOverride && current == nil {
                    let inherited = model.config.buttons[button.rawValue]
                    Text(L("沿用默认：") + [(L("单击"), inherited?.tap), (L("双击"), inherited?.doubleTap), (L("长按"), inherited?.hold)]
                        .compactMap { name, a in a.map { "\(name) \($0.summary)" } }.joined(separator: " · "))
                        .foregroundStyle(.secondary).font(.caption)
                } else {
                    gestureRow(L("单击"), \.tap)
                    if current?.repeat != true {
                        gestureRow(L("双击"), \.doubleTap)
                        gestureRow(L("长按"), \.hold)
                    }
                }
            }
            .padding(4)
        }
    }

    private func gestureRow(_ title: String, _ path: WritableKeyPath<ButtonBinding, Action?>) -> some View {
        HStack(alignment: .top) {
            Text(title).frame(width: 36, alignment: .leading).padding(.top, 3)
            ActionEditor(action: Binding(
                get: { current?[keyPath: path] },
                set: { var b = current ?? ButtonBinding(); b[keyPath: path] = $0; model.setBinding(b, for: button) }))
        }
    }
}

// MARK: - Action editor

struct ActionEditor: View {
    @Binding var action: Action?
    var macroNames: [String] = []
    var allowedKinds: [ActionKind] = ActionKind.allCases.filter { $0 != .delay }
    @State private var macroText = ""
    @State private var macroError: String?

    private var kind: Binding<ActionKind> {
        Binding(get: { ActionKind(action) }, set: { action = $0.defaultAction })
    }

    var body: some View {
        HStack(alignment: .top) {
            Picker("", selection: kind) {
                ForEach(allowedKinds) { Text($0.title).tag($0) }
            }
            .labelsHidden()
            .frame(width: 130)
            parameter
            Spacer(minLength: 0)
        }
        .labelsHidden()   // inside grouped Forms, titles would otherwise become row labels
    }

    @ViewBuilder private var parameter: some View {
        switch action {
        case .key(let combo)?:
            KeyComboField(combo: Binding(get: { combo }, set: { action = .key($0) }))
        case .media(let key)?:
            Picker("", selection: Binding(get: { key }, set: { action = .media($0) })) {
                ForEach([("playPause", L("播放/暂停")), ("next", L("下一首")), ("previous", L("上一首")), ("volumeUp", L("音量+")),
                         ("volumeDown", L("音量−")), ("mute", L("静音")), ("brightnessUp", L("亮度+")), ("brightnessDown", L("亮度−"))],
                        id: \.0) { Text($0.1).tag($0.0) }
            }
            .labelsHidden().frame(width: 140)
        case .openApp(let app)?:
            TextField("", text: Binding(get: { app }, set: { action = .openApp($0) }), prompt: Text(L("Bundle ID 或 .app 路径")))
                .frame(width: 260)
            Button(L("选择…")) {
                let panel = NSOpenPanel()
                panel.directoryURL = URL(fileURLWithPath: "/Applications")
                panel.allowedContentTypes = [.application]
                if panel.runModal() == .OK, let url = panel.url {
                    action = .openApp(Bundle(url: url)?.bundleIdentifier ?? url.path)
                }
            }
        case .shell(let command)?:
            TextField("", text: Binding(get: { command }, set: { action = .shell($0) }), prompt: Text(L("例如：open -a Terminal")))
                .font(.system(.body, design: .monospaced))
        case .text(let text)?:
            TextField("", text: Binding(get: { text }, set: { action = .text($0) }), prompt: Text(L("要输入的文字")))
        case .touchMode(let mode)?:
            Picker("", selection: Binding(get: { mode }, set: { action = .touchMode($0) })) {
                Text(L("循环切换")).tag("next")
                ForEach(TouchController.Mode.allCases, id: \.rawValue) { Text($0.title).tag($0.rawValue) }
            }
            .labelsHidden().frame(width: 140)
        case .click(let button)?:
            Picker("", selection: Binding(get: { button }, set: { action = .click($0) })) {
                Text(L("左键")).tag("left"); Text(L("右键")).tag("right"); Text(L("中键")).tag("middle")
            }
            .labelsHidden().frame(width: 100)
        case .pasteImage(let file, let send)?:
            Picker("", selection: Binding(get: { file }, set: { action = .pasteImage($0, send: send) })) {
                Text(L("选择…")).tag("")
                ForEach(Array(Set(Stickers.list() + (file.isEmpty ? [] : [file]))).sorted(), id: \.self) { Text(Stickers.title($0)).tag($0) }
            }
            .labelsHidden().frame(width: 180)
            Toggle(L("回车发送"), isOn: Binding(get: { send }, set: { action = .pasteImage(file, send: $0) }))
        case .openURL(let url)?:
            TextField("", text: Binding(get: { url }, set: { action = .openURL($0) }), prompt: Text("https://…"))
                .frame(minWidth: 260)
        case .delay(let ms)?:
            Stepper("\(ms) ms", value: Binding(get: { ms }, set: { action = .delay(max(0, $0)) }), in: 0...10_000, step: 50)
        case .runMacro(let name)?:
            Picker("", selection: Binding(get: { name }, set: { action = .runMacro($0) })) {
                Text(L("选择…")).tag("")
                ForEach(macroNames, id: \.self) { Text($0).tag($0) }
            }
            .labelsHidden().frame(width: 200)
        case .macro(let steps)?:
            VStack(alignment: .leading, spacing: 2) {
                TextEditor(text: $macroText)
                    .font(.system(.caption, design: .monospaced))
                    .frame(minHeight: 60, maxHeight: 110)
                    .border(Color.secondary.opacity(0.3))
                    .onAppear { macroText = Self.encode(steps) }
                    .onChange(of: macroText) { text in
                        guard let data = text.data(using: .utf8) else { return }
                        do {
                            let parsed = try JSONDecoder().decode([Action].self, from: data)
                            macroError = nil
                            if parsed != steps { action = .macro(parsed) }
                        } catch { macroError = L("JSON 有误，尚未保存") }
                    }
                Text(macroError ?? L("每一步是一个动作，可用 {\"type\":\"delay\",\"ms\":200} 等待"))
                    .font(.caption2).foregroundStyle(macroError == nil ? Color.secondary : Color.red)
            }
        default:
            EmptyView()
        }
    }

    static func encode(_ steps: [Action]) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return (try? encoder.encode(steps)).flatMap { String(data: $0, encoding: .utf8) } ?? "[]"
    }
}

/// Text field + "录制" button that captures the next key combination pressed.
struct KeyComboField: View {
    @Binding var combo: String
    @State private var recording = false
    @State private var monitor: Any?

    var body: some View {
        HStack {
            TextField("", text: $combo, prompt: Text(L("例如 cmd+shift+4")))
                .font(.system(.body, design: .monospaced))
                .frame(width: 180)
                .foregroundStyle(KeyCombo(combo) == nil ? Color.red : Color.primary)
            Button(recording ? L("请按下组合键…") : L("录制")) { recording ? stop() : start() }
        }
        .onDisappear { stop() }
    }

    private func start() {
        recording = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { event in
            if let text = Self.describe(event) { combo = text }
            stop()
            return nil
        }
    }

    private func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        recording = false
    }

    static func describe(_ event: NSEvent) -> String? {
        guard let name = KeyCombo.keyCodes.first(where: { $0.value == Int(event.keyCode) })?.key else { return nil }
        let preferred = ["return", "escape", "delete"]  // pick canonical names for aliased keys
        let key = KeyCombo.keyCodes.filter { $0.value == Int(event.keyCode) }.map(\.key)
            .first(where: preferred.contains) ?? name
        var parts: [String] = []
        let flags = event.modifierFlags
        if flags.contains(.control) { parts.append("ctrl") }
        if flags.contains(.option) { parts.append("alt") }
        if flags.contains(.shift) { parts.append("shift") }
        if flags.contains(.command) { parts.append("cmd") }
        parts.append(key)
        return parts.joined(separator: "+")
    }
}

// MARK: - Touch

struct TouchTab: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        Form {
            Picker(L("默认模式"), selection: $model.config.touch.mode) {
                ForEach(TouchController.Mode.allCases, id: \.rawValue) { Text($0.title).tag($0.rawValue) }
            }
            Text(L("电源键默认用来循环切换模式；也可以给任意按键设置「触控板模式」动作。"))
                .font(.caption).foregroundStyle(.secondary)
            Section(L("光标")) {
                slider(L("指针速度"), $model.config.touch.cursorSpeed, 0.2...3)
                slider(L("加速度"), $model.config.touch.acceleration, 0...3)
                Toggle(L("轻点触控板即点击"), isOn: $model.config.touch.tapToClick)
                Text(L("移动指针后 1 秒内按下触控板 = 鼠标点击（可拖拽）；其余时候按下 = 确定键，执行它的映射（例如回车发送消息）。"))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section(L("滚动")) {
                slider(L("滚动速度"), $model.config.touch.scrollSpeed, 0.2...3)
                Toggle(L("自然滚动（内容跟随手指）"), isOn: $model.config.touch.naturalScroll)
            }
            Section(L("滑动手势")) {
                ForEach([("up", L("上划")), ("down", L("下划")), ("left", L("左划")), ("right", L("右划"))], id: \.0) { dir, title in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(title).font(.headline)
                        ActionEditor(action: Binding(get: { model.config.touch.swipe[dir] },
                                                     set: { model.config.touch.swipe[dir] = $0 }))
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.vertical, 2)
                }
            }
        }
        .formStyle(.grouped)
    }

    private func slider(_ title: String, _ value: Binding<Double>, _ range: ClosedRange<Double>) -> some View {
        HStack {
            Text(title).frame(width: 80, alignment: .leading)
            Slider(value: value, in: range)
            Text(String(format: "%.1f", value.wrappedValue)).monospacedDigit().frame(width: 36)
        }
    }
}

// MARK: - Timing

struct TimingTab: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        Form {
            row(L("双击间隔"), $model.config.timing.doubleTapMs, 150...600, L("两次按下的最大间隔；越短单击反应越快"))
            row(L("长按时长"), $model.config.timing.holdMs, 250...1200, L("按住超过这个时间算长按"))
            row(L("连发延迟"), $model.config.timing.repeatDelayMs, 150...1000, L("开启连发的按键，按住后多久开始重复"))
            row(L("连发间隔"), $model.config.timing.repeatIntervalMs, 20...300, L("重复的速度"))
        }
        .formStyle(.grouped)
    }

    private func row(_ title: String, _ value: Binding<Int>, _ range: ClosedRange<Double>, _ help: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(title).frame(width: 80, alignment: .leading)
                Slider(value: Binding(get: { Double(value.wrappedValue) }, set: { value.wrappedValue = Int($0) }),
                       in: range, step: 10)
                Text("\(value.wrappedValue) ms").monospacedDigit().frame(width: 64, alignment: .trailing)
            }
            Text(help).font(.caption).foregroundStyle(.secondary)
        }
    }
}

// MARK: - Status

struct StatusTab: View {
    @ObservedObject var model: SettingsModel
    private let timer = Timer.publish(every: 2, on: .main, in: .common).autoconnect()

    var body: some View {
        Form {
            Section(L("语言")) {
                Picker(L("语言"), selection: Binding(get: { model.language }, set: { model.language = $0 })) {
                    ForEach(AppLanguage.allCases, id: \.self) { Text($0.menuTitle).tag($0) }
                }
                .pickerStyle(.segmented)
            }
            Section(L("运行状态")) {
                ForEach(model.status, id: \.0) { item in
                    LabeledContent(item.0) { Text(item.1).textSelection(.enabled) }
                }
            }
            Section(L("操作")) {
                if ComponentSetup.available {
                    Button(L("安装 / 修复组件（驱动 + 授权）…")) { model.actions["installComponents"]?() }
                }
                HStack {
                    Button(L("重新连接遥控器麦克风")) { model.actions["reconnectMic"]?() }
                    Button(L("安装蓝牙调试描述文件…")) { model.actions["openProfilePage"]?() }
                }
                HStack {
                    Button(L("辅助功能设置…")) { model.actions["openAccessibility"]?() }
                    Button(L("输入监控设置…")) { model.actions["openInputMonitoring"]?() }
                }
                HStack {
                    Button(L("导出遥控器设置…")) { model.actions["exportSettings"]?() }
                    Button(L("导入遥控器设置…")) { model.actions["importSettings"]?() }
                }
                HStack {
                    Button(L("在 Finder 中显示配置文件")) { NSWorkspace.shared.activateFileViewerSelecting([model.store.url]) }
                    Button(L("打开日志")) { NSWorkspace.shared.open(Log.fileURL) }
                }
                Toggle(L("在 Dock 中显示"), isOn: Binding(get: { DockPresence.isEnabled },
                                                    set: { DockPresence.isEnabled = $0; model.refreshStatus() }))
                Toggle(L("开机自动启动"), isOn: Binding(get: { LoginItem.isEnabled },
                                                set: { LoginItem.setEnabled($0); model.refreshStatus() }))
                Button(L("恢复默认按键配置"), role: .destructive) { model.config = .default }
            }
        }
        .formStyle(.grouped)
        .onAppear { model.refreshStatus() }
        .onReceive(timer) { _ in model.refreshStatus() }
    }
}

// MARK: - Window

final class SettingsWindowController {
    private var window: NSWindow?
    let model: SettingsModel
    /// Docs preview: a distinct title so it isn't mistaken for the real settings window.
    var titleOverride: String?

    init(model: SettingsModel) { self.model = model }

    func show() {
        model.reloadFromDisk()
        if window == nil {
            let w = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(model: model)))
            w.title = titleOverride ?? L("RemoteVoice 设置")
            NotificationCenter.default.addObserver(forName: .appLanguageChanged, object: nil, queue: .main) { [weak w] _ in
                w?.title = L("RemoteVoice 设置")
            }
            w.styleMask = [.titled, .closable, .miniaturizable, .resizable]
            w.setContentSize(NSSize(width: 1280, height: 860))
            w.isReleasedWhenClosed = false
            w.center()
            window = w
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}
