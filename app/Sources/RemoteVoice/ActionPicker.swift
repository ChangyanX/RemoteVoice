import AppKit
import SwiftUI

// Editor shown under the remote map for the selected button + gesture: category chips, a grid of preset
// actions with radio selection, custom entries, the "while held" behaviour, and gesture speed.

struct ActionPreset: Identifiable {
    let title: String
    let action: Action
    var id: String { title }
}

enum PresetCategory: String, CaseIterable, Identifiable {
    case all, keys, custom, system, input, macro, app, web, mouse, command, voice, wheel
    var id: String { rawValue }
    var title: String {
        switch self {
        case .all: return L("全部")
        case .keys: return L("常用按键")
        case .custom: return L("自定义快捷键")
        case .system: return L("系统与媒体")
        case .input: return L("输入文字")
        case .macro: return L("组合动作")
        case .app: return L("打开 App")
        case .web: return L("打开网址")
        case .mouse: return L("触控板与鼠标")
        case .command: return L("运行命令")
        case .voice: return L("语音")
        case .wheel: return L("表情轮盘")
        }
    }
}

enum Presets {
    static var keys: [ActionPreset] { [
        .init(title: "Esc", action: .key("escape")), .init(title: L("回车"), action: .key("return")),
        .init(title: L("⌘ 回车"), action: .key("cmd+return")), .init(title: L("⇧ 回车"), action: .key("shift+return")),
        .init(title: L("空格"), action: .key("space")), .init(title: L("退格"), action: .key("delete")),
        .init(title: "Tab", action: .key("tab")), .init(title: "⇧ Tab", action: .key("shift+tab")),
        .init(title: L("向后删除（Delete）"), action: .key("forwarddelete")),
        .init(title: L("全部删除"), action: .macro([.key("cmd+a"), .delay(40), .key("delete")])),
        .init(title: L("复制"), action: .key("cmd+c")), .init(title: L("粘贴"), action: .key("cmd+v")),
        .init(title: L("剪切"), action: .key("cmd+x")), .init(title: L("全选"), action: .key("cmd+a")),
        .init(title: L("撤销"), action: .key("cmd+z")), .init(title: L("重做"), action: .key("cmd+shift+z")),
        .init(title: L("查找"), action: .key("cmd+f")), .init(title: L("保存"), action: .key("cmd+s")),
        .init(title: L("删除到行首"), action: .key("cmd+delete")), .init(title: L("关闭窗口"), action: .key("cmd+w")),
        .init(title: L("退出 App"), action: .key("cmd+q")), .init(title: L("最小化窗口"), action: .key("cmd+m")),
        .init(title: L("切换全屏"), action: .key("ctrl+cmd+f")), .init(title: L("新标签页"), action: .key("cmd+t")),
        .init(title: L("上一个标签页"), action: .key("ctrl+shift+tab")), .init(title: L("下一个标签页"), action: .key("ctrl+tab")),
        .init(title: L("切换同 App 窗口"), action: .key("cmd+`")), .init(title: L("隐藏 App"), action: .key("cmd+h")),
        .init(title: L("新窗口"), action: .key("cmd+n")),
        .init(title: "↑", action: .key("up")), .init(title: "↓", action: .key("down")),
        .init(title: "←", action: .key("left")), .init(title: "→", action: .key("right")),
        .init(title: L("向上翻页"), action: .key("pageup")), .init(title: L("向下翻页"), action: .key("pagedown")),
        .init(title: L("滚到顶部"), action: .key("cmd+up")), .init(title: L("滚到底部"), action: .key("cmd+down")),
    ] }
    static var system: [ActionPreset] { [
        .init(title: L("切换 App"), action: .key("cmd+tab")), .init(title: L("调度中心"), action: .key("ctrl+up")),
        .init(title: L("App 窗口"), action: .key("ctrl+down")), .init(title: L("左边的桌面"), action: .key("ctrl+left")),
        .init(title: L("右边的桌面"), action: .key("ctrl+right")), .init(title: L("显示桌面"), action: .key("f11")),
        .init(title: L("聚焦搜索"), action: .key("cmd+space")),
        // screenshots (macOS built-in shortcuts; "→ 剪贴板" variants add Control)
        .init(title: L("截屏（全屏）"), action: .key("cmd+shift+3")),
        .init(title: L("截屏（选区）"), action: .key("cmd+shift+4")),
        .init(title: L("截屏（窗口）"), action: .macro([.key("cmd+shift+4"), .delay(150), .key("space")])),
        .init(title: L("截屏 / 录屏工具栏"), action: .key("cmd+shift+5")),
        .init(title: L("全屏截到剪贴板"), action: .key("ctrl+cmd+shift+3")),
        .init(title: L("选区截到剪贴板"), action: .key("ctrl+cmd+shift+4")),
        .init(title: L("窗口截到剪贴板"), action: .macro([.key("ctrl+cmd+shift+4"), .delay(150), .key("space")])),
        .init(title: L("锁定屏幕"), action: .key("ctrl+cmd+q")),
        .init(title: L("播放 / 暂停"), action: .media("playPause")), .init(title: L("上一首"), action: .media("previous")),
        .init(title: L("下一首"), action: .media("next")), .init(title: L("音量 +"), action: .media("volumeUp")),
        .init(title: L("音量 −"), action: .media("volumeDown")), .init(title: L("静音"), action: .media("mute")),
        .init(title: L("亮度 +"), action: .media("brightnessUp")), .init(title: L("亮度 −"), action: .media("brightnessDown")),
    ] }
    static var mouse: [ActionPreset] { [
        .init(title: L("鼠标左键"), action: .click("left")), .init(title: L("鼠标右键（菜单）"), action: .click("right")),
        .init(title: L("切换触控板模式"), action: .touchMode("next")), .init(title: L("触控板：光标"), action: .touchMode("cursor")),
        .init(title: L("触控板：滚动"), action: .touchMode("scroll")), .init(title: L("触控板：滑动手势"), action: .touchMode("swipe")),
        .init(title: L("触控板：关闭"), action: .touchMode("off")),
    ] }
    static var voice: [ActionPreset] { [.init(title: L("按住说话（遥控器麦克风）"), action: .pushToTalk)] }

    static let candidateApps = [
        "com.apple.finder", "com.apple.Safari", "com.google.Chrome", "com.apple.Terminal", "com.apple.Notes",
        "com.anthropic.claudefordesktop", "com.openai.chat", "com.tencent.xinWeChat", "com.microsoft.VSCode",
        "com.apple.Music", "com.apple.systempreferences",
    ]
    static var apps: [ActionPreset] {
        [.init(title: L("打开 RemoteVoice"), action: .openRemoteVoice)] + candidateApps.filter { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) != nil }
            .map { .init(title: L("打开 ") + ActionText.appName($0), action: .openApp($0)) }
    }

    static func isPreset(_ action: Action?) -> Bool {
        guard let action else { return false }
        return (keys + system + mouse + voice).contains { $0.action == action }
    }
}

struct ActionPickerPanel: View {
    @ObservedObject var model: SettingsModel
    @State private var category: PresetCategory = .all

    private var sel: MapSelection { model.selection }
    private var inherited: Bool { !model.selectedApp.isEmpty && model.binding(for: sel.button) == nil }
    private var effective: ButtonBinding? {
        model.binding(for: sel.button) ?? (model.selectedApp.isEmpty ? nil : model.config.buttons[sel.button.rawValue])
    }
    private var current: Action? { sel.gesture.path.flatMap { effective?[keyPath: $0] } }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            if inherited {
                Text(L("这个按键在「\(model.config.apps[model.selectedApp]?.name ?? "")」方案里沿用默认设置；在这里修改后只对该 App 生效。"))
                    .font(.caption).foregroundStyle(.secondary)
            }
            if sel.gesture == .whileHeld {
                whileHeldEditor
            } else {
                chips
                sections
            }
        }
        .padding(20)
        .background(RoundedRectangle(cornerRadius: 16).fill(Color.secondary.opacity(0.05)))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.secondary.opacity(0.15)))
    }

    // MARK: header

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: sel.button.symbol).foregroundStyle(Color.accentColor)
            Text(sel.button.shortTitle).font(.title2.weight(.bold))
            Text(sel.gesture.title)
                .font(.callout.weight(.semibold))
                .padding(.horizontal, 10).padding(.vertical, 3)
                .background(Capsule().fill(Color.accentColor.opacity(0.15)))
                .foregroundStyle(Color.accentColor)
            Spacer()
            Text(L("自动保存")).font(.caption).foregroundStyle(.secondary)
            if sel.gesture != .whileHeld {
                Toggle(L("禁用此动作"), isOn: Binding(get: { current == Action.none },
                                               set: { set($0 ? Action.none : nil) }))
                    .toggleStyle(.switch)
                Button(L("清除设置")) { set(nil) }
            }
            if !model.selectedApp.isEmpty && model.binding(for: sel.button) != nil {
                Button(L("恢复沿用默认")) { model.setBinding(nil, for: sel.button) }
            }
        }
    }

    private var chips: some View {
        HStack(spacing: 6) {
            ForEach(PresetCategory.allCases.filter { ($0 != .voice && $0 != .wheel) || sel.gesture == .hold }) { c in
                Button { category = c } label: {
                    Text(c.title)
                        .padding(.horizontal, 12).padding(.vertical, 5)
                        .background(Capsule().fill(category == c ? Color.accentColor : Color.secondary.opacity(0.1)))
                        .foregroundStyle(category == c ? Color.white : Color.primary)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func show(_ c: PresetCategory) -> Bool { category == .all || category == c }

    @ViewBuilder private var sections: some View {
        if show(.voice) && sel.gesture == .hold { grid(L("语音"), Presets.voice) }
        if show(.wheel) && sel.gesture == .hold { emojiWheel }
        if show(.keys) { grid(L("常用按键"), Presets.keys) }
        if show(.custom) { customShortcut }
        if show(.system) { grid(L("系统与媒体"), Presets.system) }
        if show(.input) { textInput }
        if show(.macro) { macro }
        if show(.app) { apps }
        if show(.web) { website }
        if show(.mouse) { grid(L("触控板与鼠标"), Presets.mouse) }
        if show(.command) { command }
    }

    private let columns = [GridItem(.adaptive(minimum: 150), spacing: 8)]

    private func grid(_ title: String, _ presets: [ActionPreset]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.headline)
            LazyVGrid(columns: columns, alignment: .leading, spacing: 8) {
                ForEach(presets) { p in RadioTile(title: p.title, isOn: current == p.action) { set(p.action) } }
            }
        }
    }

    private var customShortcut: some View {
        let isCustomKey: Bool = { if case .key = current, !Presets.isPreset(current) { return true }; return false }()
        return VStack(alignment: .leading, spacing: 8) {
            Text(L("自定义快捷键")).font(.headline)
            HStack {
                RadioTile(title: L("自定义快捷键"), isOn: isCustomKey) { if !isCustomKey { set(.key("cmd+shift+4")) } }
                    .frame(width: 180)
                if case .key(let combo)? = current, isCustomKey {
                    KeyComboField(combo: Binding(get: { combo }, set: { set(.key($0)) }))
                    Text(ActionText.prettyCombo(combo)).foregroundStyle(.secondary)
                }
            }
        }
    }

    private var emojiWheel: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L("表情轮盘")).font(.headline)
            RadioTile(title: L("按住打开表情轮盘"), isOn: current == .emojiWheel) { set(.emojiWheel) }
                .frame(width: 220)
            Text(L("按住这个键弹出轮盘，在触控板上往某个方向滑选中表情，松开按键就输入它；不滑动直接松开 = 取消。轮盘打开时触控板不移动指针。"))
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(alignment: .center, spacing: 8) {
                Text(L("轮盘上的表情（从正上方顺时针）")).font(.subheadline)
                Spacer()
                Button(L("恢复默认表情")) { model.config.emojiWheel = RemoteConfig.defaultEmojiWheel }
                    .disabled(model.config.emojiWheel == RemoteConfig.defaultEmojiWheel)
            }
            HStack(spacing: 6) {
                ForEach(0..<8, id: \.self) { i in
                    TextField("", text: Binding(
                        get: { model.config.emojiWheel.indices.contains(i) ? model.config.emojiWheel[i] : "" },
                        set: { value in
                            var list = model.config.emojiWheel
                            while list.count <= i { list.append("") }
                            list[i] = String(value.prefix(4))
                            model.config.emojiWheel = list
                        }))
                        .font(.system(size: 22))
                        .multilineTextAlignment(.center)
                        .frame(width: 52)
                        .accessibilityLabel(L("表情 \(i + 1)"))
                }
            }
            Text(L("点格子后按 ⌃⌘空格 可以打开系统表情面板；留空的格子不会出现在轮盘上。"))
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private var textInput: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L("输入文字")).font(.headline)
            HStack {
                RadioTile(title: L("输入一段文字"), isOn: { if case .text = current { return true }; return false }()) {
                    if case .text = current {} else { set(.text("")) }
                }
                .frame(width: 180)
                if case .text(let t)? = current {
                    TextField(L("例如：常用回复、邮箱签名…"), text: Binding(get: { t }, set: { set(.text($0)) }))
                }
            }
        }
    }

    private var macro: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(L("组合动作")).font(.headline)
                Spacer()
                Button(L("管理组合动作…")) { model.page = "macros" }
            }
            LazyVGrid(columns: columns, alignment: .leading, spacing: 8) {
                ForEach(model.config.macros) { macro in
                    RadioTile(title: L("\(macro.name)（\(macro.steps.count) 步）"), isOn: current == .runMacro(macro.name)) {
                        set(.runMacro(macro.name))
                    }
                }
            }
            if model.config.macros.isEmpty {
                Text(L("还没有组合动作，点「管理组合动作…」新建。")).font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private var website: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L("打开网址")).font(.headline)
            HStack {
                RadioTile(title: L("打开一个网址"), isOn: { if case .openURL = current { return true }; return false }()) {
                    if case .openURL = current {} else { set(.openURL("https://")) }
                }
                .frame(width: 180)
                if case .openURL(let u)? = current {
                    TextField("https://chatgpt.com", text: Binding(get: { u }, set: { set(.openURL($0)) }))
                }
            }
        }
    }

    private var apps: some View {
        let isCustom: Bool = {
            if case .openApp = current { return !Presets.apps.contains { $0.action == current } }
            return false
        }()
        return VStack(alignment: .leading, spacing: 8) {
            Text(L("打开 App")).font(.headline)
            LazyVGrid(columns: columns, alignment: .leading, spacing: 8) {
                ForEach(Presets.apps) { p in RadioTile(title: p.title, isOn: current == p.action) { set(p.action) } }
                RadioTile(title: isCustom ? L("打开 \(customAppName)") : L("选择其他 App…"), isOn: isCustom) {
                    let panel = NSOpenPanel()
                    panel.directoryURL = URL(fileURLWithPath: "/Applications")
                    panel.allowedContentTypes = [.application]
                    if panel.runModal() == .OK, let url = panel.url {
                        set(.openApp(Bundle(url: url)?.bundleIdentifier ?? url.path))
                    }
                }
            }
        }
    }

    private var customAppName: String {
        if case .openApp(let app)? = current { return ActionText.appName(app) }
        return ""
    }

    private var command: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L("运行命令")).font(.headline)
            HStack {
                RadioTile(title: L("运行 shell 命令"), isOn: { if case .shell = current { return true }; return false }()) {
                    if case .shell = current {} else { set(.shell("")) }
                }
                .frame(width: 180)
                if case .shell(let c)? = current {
                    TextField(L("例如：open -a Terminal ~/Documents"), text: Binding(get: { c }, set: { set(.shell($0)) }))
                        .font(.system(.body, design: .monospaced))
                }
            }
        }
    }

    // MARK: while held

    private var whileHeldEditor: some View {
        let repeating = effective?.repeat == true
        return VStack(alignment: .leading, spacing: 10) {
            Text(L("选择按住时的行为")).font(.headline)
            HStack(alignment: .top, spacing: 12) {
                behaviourCard(on: repeating, title: L("重复单击动作：\(ActionText.short(effective?.tap))"),
                              detail: L("按住后每隔一小段时间重复执行单击动作，松开停止。适合方向键、音量。开启后双击和长按不生效。")) {
                    setRepeat(true)
                }
                behaviourCard(on: !repeating, title: L("不重复（区分单击 / 双击 / 长按）"),
                              detail: L("按住超过「长按时长」执行长按动作；设置了双击时，单击会稍等片刻再执行。")) {
                    setRepeat(false)
                }
            }
        }
    }

    private func behaviourCard(on: Bool, title: String, detail: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Image(systemName: on ? "largecircle.fill.circle" : "circle").foregroundStyle(on ? Color.accentColor : .secondary)
                    Text(title).fontWeight(.semibold)
                }
                Text(detail).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: 90, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: 10).fill(on ? Color.accentColor.opacity(0.1) : Color.secondary.opacity(0.06)))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(on ? Color.accentColor : .clear, lineWidth: 1.5))
        }
        .buttonStyle(.plain)
    }

    // MARK: writes

    private func editableBinding() -> ButtonBinding {
        model.binding(for: sel.button) ?? model.config.buttons[sel.button.rawValue] ?? ButtonBinding()
    }

    private func set(_ action: Action?) {
        guard let path = sel.gesture.path else { return }
        var b = editableBinding()
        b[keyPath: path] = action
        model.setBinding(b, for: sel.button)
    }

    private func setRepeat(_ on: Bool) {
        var b = editableBinding()
        b.repeat = on ? true : nil
        model.setBinding(b, for: sel.button)
    }
}

struct RadioTile: View {
    let title: String
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: isOn ? "largecircle.fill.circle" : "circle")
                    .foregroundStyle(isOn ? Color.accentColor : .secondary)
                Text(title).lineLimit(1).truncationMode(.tail)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12).padding(.vertical, 9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 8).fill(isOn ? Color.accentColor.opacity(0.12) : Color.secondary.opacity(0.08)))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(isOn ? Color.accentColor : .clear, lineWidth: 1.2))
        }
        .buttonStyle(.plain)
    }
}

struct SpeedPanel: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L("按键速度")).font(.title2.weight(.bold))
            Text(L("所有按键共用这些识别时间。")).foregroundStyle(.secondary)
            HStack(alignment: .top, spacing: 32) {
                slider(L("双击间隔"), $model.config.timing.doubleTapMs, 150...600)
                slider(L("长按时长"), $model.config.timing.holdMs, 250...1200)
            }
            HStack(alignment: .top, spacing: 32) {
                slider(L("连发延迟"), $model.config.timing.repeatDelayMs, 150...1000)
                slider(L("连发间隔"), $model.config.timing.repeatIntervalMs, 20...300)
            }
        }
        .padding(20)
        .background(RoundedRectangle(cornerRadius: 16).fill(Color.secondary.opacity(0.05)))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.secondary.opacity(0.15)))
    }

    private func slider(_ title: String, _ value: Binding<Int>, _ range: ClosedRange<Double>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title).font(.headline)
                Spacer()
                Text("\(value.wrappedValue) ms").font(.system(.body, design: .monospaced))
            }
            Slider(value: Binding(get: { Double(value.wrappedValue) }, set: { value.wrappedValue = Int($0) }),
                   in: range, step: 10) {
                EmptyView()
            } minimumValueLabel: {
                Text("\(Int(range.lowerBound))").font(.caption.monospaced()).foregroundStyle(.secondary)
            } maximumValueLabel: {
                Text("\(Int(range.upperBound))").font(.caption.monospaced()).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity)
    }
}
