import AppKit
import SwiftUI

// Visual key-mapping page: a drawn Siri Remote (3rd gen, A2854) in the middle, one card per button on the
// left/right, connector lines from each card to its button, tiles for 单击 / 双击 / 长按 that open an editor.

// MARK: - Anchors for connector lines

private struct MapAnchorKey: PreferenceKey {
    static var defaultValue: [String: Anchor<CGPoint>] = [:]
    static func reduce(value: inout [String: Anchor<CGPoint>], nextValue: () -> [String: Anchor<CGPoint>]) {
        value.merge(nextValue()) { $1 }
    }
}

private extension View {
    func mapAnchor(_ id: String, _ point: UnitPoint = .center) -> some View {
        anchorPreference(key: MapAnchorKey.self, value: .unitPoint(point)) { [id: $0] }
    }
}

// MARK: - Selection

enum MapGesture: String {
    case tap, doubleTap, hold, whileHeld
    var title: String {
        switch self {
        case .tap: return L("单击")
        case .doubleTap: return L("双击")
        case .hold: return L("长按")
        case .whileHeld: return L("按住时")
        }
    }
    var path: WritableKeyPath<ButtonBinding, Action?>? {
        switch self {
        case .tap: return \.tap
        case .doubleTap: return \.doubleTap
        case .hold: return \.hold
        case .whileHeld: return nil
        }
    }
}

struct MapSelection: Equatable {
    var button: RemoteButton
    var gesture: MapGesture
}

// MARK: - Button metadata

extension RemoteButton {
    var symbol: String {
        switch self {
        case .up: return "chevron.up"
        case .down: return "chevron.down"
        case .left: return "chevron.left"
        case .right: return "chevron.right"
        case .select: return "circle.circle"
        case .back: return "chevron.backward"
        case .tv: return "tv"
        case .playPause: return "playpause"
        case .volumeUp: return "speaker.plus"
        case .volumeDown: return "speaker.minus"
        case .mute: return "speaker.slash"
        case .siri: return "mic"
        case .power: return "power"
        }
    }

    var shortTitle: String {
        switch self {
        case .up: return L("上键")
        case .down: return L("下键")
        case .left: return L("左键")
        case .right: return L("右键")
        case .select: return L("确定键（按下触控板）")
        case .back: return L("返回键")
        case .tv: return L("TV 键")
        case .playPause: return L("播放 / 暂停")
        case .volumeUp: return L("音量 +")
        case .volumeDown: return L("音量 −")
        case .mute: return L("静音键")
        case .siri: return L("Siri 语音键")
        case .power: return L("电源键")
        }
    }

    /// Card order follows each button's height on the remote so connector lines don't cross.
    static let leftColumn: [RemoteButton] = [.up, .left, .select, .back, .playPause, .mute]
    static let rightColumn: [RemoteButton] = [.power, .right, .down, .siri, .tv, .volumeUp, .volumeDown]
}

// MARK: - Friendly action text

enum ActionText {
    static func short(_ action: Action?) -> String {
        guard let action else { return L("无动作") }
        // a named preset reads better than its raw shortcut ("复制" instead of "⌘C")
        if let preset = (Presets.keys + Presets.system + Presets.emoji + Presets.symbols + Presets.mouse).first(where: { $0.action == action }) {
            return preset.title
        }
        switch action {
        case .none: return L("无动作")
        case .key(let combo): return prettyCombo(combo)
        case .media(let m):
            return ["playPause": L("播放/暂停"), "next": L("下一首"), "previous": L("上一首"), "volumeUp": L("音量 +"),
                    "volumeDown": L("音量 −"), "mute": L("静音"), "brightnessUp": L("亮度 +"), "brightnessDown": L("亮度 −")][m] ?? m
        case .openApp(let app): return L("打开 ") + appName(app)
        case .shell: return L("运行命令")
        case .text(let t): return L("输入「\(t.prefix(8))」")
        case .macro(let steps): return L("组合动作 \(steps.count) 步")
        case .delay(let ms): return L("等待 \(ms)ms")
        case .pushToTalk: return L("按住说话")
        case .touchMode(let m):
            return m == "next" ? L("切换触控板模式") : L("触控板：") + (TouchController.Mode(rawValue: m)?.title ?? m)
        case .click(let b): return ["left": L("鼠标左键"), "right": L("鼠标右键"), "middle": L("鼠标中键")][b] ?? b
        case .openURL(let u): return L("打开 ") + (URL(string: u)?.host ?? u)
        case .runMacro(let n): return n.isEmpty ? L("组合动作") : n
        case .openRemoteVoice: return L("打开 RemoteVoice")
        case .pasteImage(let f, let send): return L("发送图片「\(Stickers.title(f))」") + (send ? " ⏎" : "")
        }
    }

    static func prettyCombo(_ combo: String) -> String {
        let names: [String: String] = [
            "cmd": "⌘", "command": "⌘", "shift": "⇧", "alt": "⌥", "opt": "⌥", "option": "⌥", "ctrl": "⌃",
            "control": "⌃", "fn": "fn ", "return": L("回车"), "enter": L("回车"), "escape": "Esc", "esc": "Esc",
            "space": L("空格"), "tab": "Tab", "delete": L("退格"), "backspace": L("退格"), "forwarddelete": L("删除"),
            "up": "↑", "down": "↓", "left": "←", "right": "→", "pageup": "PgUp", "pagedown": "PgDn",
            "home": "Home", "end": "End",
        ]
        let parts = combo.lowercased().split(separator: "+").map { String($0).trimmingCharacters(in: .whitespaces) }
        let special: [String: String] = ["ctrl+up": L("调度中心"), "cmd+tab": L("切换 App"), "cmd+space": L("聚焦搜索")]
        if let s = special[parts.joined(separator: "+")] { return s }
        return parts.map { names[$0] ?? $0.uppercased() }.joined()
    }

    static func appName(_ app: String) -> String {
        if app.hasSuffix(".app") || app.hasPrefix("/") {
            return FileManager.default.displayName(atPath: app).replacingOccurrences(of: ".app", with: "")
        }
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app) {
            return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
        }
        return app
    }
}

// MARK: - Page

struct RemoteMapPage: View {
    @ObservedObject var model: SettingsModel
    private var selected: RemoteButton? { model.selection.button }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Divider()
            ProfileBar(model: model)
                .padding(.horizontal, 24).padding(.vertical, 12)
            ScrollViewReader { scroller in
            ScrollView {
                HStack(alignment: .top, spacing: 0) {
                    column(RemoteButton.leftColumn, side: .leading)
                    RemoteIllustration(selected: selected, onSelect: { model.selection = MapSelection(button: $0, gesture: .tap) })
                        .frame(width: 180)
                        .padding(.top, 70)
                        .padding(.horizontal, 70)
                    column(RemoteButton.rightColumn, side: .trailing)
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 24)
                .overlayPreferenceValue(MapAnchorKey.self) { anchors in
                    GeometryReader { proxy in connectors(anchors, proxy) }
                        .allowsHitTesting(false)
                }
                ActionPickerPanel(model: model)
                    .padding(.horizontal, 24)
                    .padding(.bottom, 16)
                    .id("actionEditor")
                SpeedPanel(model: model)
                    .padding(.horizontal, 24)
                    .padding(.bottom, 24)
            }
            .onChange(of: model.editorScrollRequest) { _ in
                withAnimation(.easeInOut(duration: 0.35)) { scroller.scrollTo("actionEditor", anchor: .top) }
            }
            }
        }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 24) {
            VStack(alignment: .leading, spacing: 6) {
                Text(L("按键映射")).font(.system(size: 26, weight: .bold))
                Text(L("点击按键卡片里的「单击 / 双击 / 长按」进行设置")).foregroundStyle(.secondary)
                Toggle(L("启用按键映射"), isOn: Binding(get: { model.mappingEnabled() },
                                                set: { model.setMappingEnabled($0); model.refreshStatus() }))
                    .toggleStyle(.switch)
                    .padding(.top, 4)
            }
            Spacer()
            DeviceCard(model: model)
        }
        .padding(.horizontal, 24).padding(.vertical, 18)
    }

    private func column(_ buttons: [RemoteButton], side: HorizontalEdge) -> some View {
        VStack(spacing: 12) {
            ForEach(buttons, id: \.self) { button in
                ButtonCard(model: model, button: button, isSelected: selected == button)
                    .mapAnchor("card.\(button.rawValue)", side == .leading ? .trailing : .leading)
            }
        }
        .frame(minWidth: 330, maxWidth: 400)
    }

    private func connectors(_ anchors: [String: Anchor<CGPoint>], _ proxy: GeometryProxy) -> some View {
        ZStack {
            ForEach(RemoteButton.allCases, id: \.self) { button in
                if let card = anchors["card.\(button.rawValue)"], let dot = anchors["dot.\(button.rawValue)"] {
                    let a = proxy[card], b = proxy[dot]
                    let isSelected = selected == button
                    Path { p in
                        let dx = (b.x - a.x) * 0.5
                        p.move(to: a)
                        p.addCurve(to: b, control1: CGPoint(x: a.x + dx, y: a.y), control2: CGPoint(x: b.x - dx, y: b.y))
                    }
                    .stroke(isSelected ? Color.accentColor : Color.secondary.opacity(0.35),
                            lineWidth: isSelected ? 2 : 1)
                    Circle()
                        .fill(isSelected ? Color.accentColor : Color.secondary.opacity(0.5))
                        .frame(width: isSelected ? 7 : 5)
                        .position(b)
                }
            }
        }
    }
}

// MARK: - Header pieces

struct DeviceCard: View {
    @ObservedObject var model: SettingsModel
    private let timer = Timer.publish(every: 2, on: .main, in: .common).autoconnect()

    private var siriRemote: PairedRemote? { model.remotes.first { $0.isSiriRemote } }
    private var otherRemotes: [PairedRemote] { model.remotes.filter { $0.id != siriRemote?.id } }

    var body: some View {
        let remote = model.statusValue(L("遥控器"))
        let connected = remote.contains(L("已连接"))
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text("Apple Siri Remote").font(.headline)
                Spacer()
                connectButton
                otherRemotesMenu
            }
            Text(L("第三代 · A2854")).font(.subheadline).foregroundStyle(.secondary)
            HStack(spacing: 10) {
                Label(connected ? L("已连接") : L("未连接"), systemImage: "circle.fill")
                    .foregroundStyle(connected ? .green : .secondary)
                if connected, let battery = model.battery() {
                    HStack(spacing: 4) {
                        Image(systemName: battery.symbol).font(.system(size: 12))
                        Text(battery.text)
                    }
                    .foregroundStyle(battery.level <= 10 && !battery.externalPower ? Color.red
                                     : (battery.isLow ? Color.orange : Color.secondary))
                    .help(L("遥控器电量"))
                }
                Label(model.statusValue(L("遥控器麦克风")), systemImage: "mic")
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .font(.caption)
            .labelStyle(CompactLabelStyle())
            if let message = model.remoteMessage {
                Text(message).font(.caption2).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(14)
        .frame(width: 380, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color.accentColor.opacity(0.08)))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.accentColor.opacity(0.6), lineWidth: 1.5))
        .onAppear { model.refreshStatus(); model.refreshRemotes() }
        .onReceive(timer) { _ in model.refreshStatus(); model.refreshRemotes() }
    }

    @ViewBuilder private var connectButton: some View {
        if let siri = siriRemote {
            if model.busyRemotes.contains(siri.id) {
                ProgressView().controlSize(.small)
            } else {
                Button(siri.connected ? L("断开") : L("连接")) { model.setRemote(siri, connected: !siri.connected) }
                    .controlSize(.small)
                    .help(siri.connected ? L("断开这个遥控器的蓝牙连接（按遥控器任意键或点「连接」可重新连上）")
                                         : L("重新连接这个遥控器"))
            }
        }
    }

    private var otherRemotesMenu: some View {
        Menu {
            if model.remotes.isEmpty {
                Text(L("没有找到已配对的遥控器（需要蓝牙权限）"))
            }
            ForEach(model.remotes) { remote in
                Button {
                    model.setRemote(remote, connected: !remote.connected)
                } label: {
                    Text(SettingsDeviceMenu.title(for: remote))
                }
                .disabled(model.busyRemotes.contains(remote.id))
            }
            Divider()
            Button(L("打开蓝牙设置…")) {
                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.BluetoothSettings")!)
            }
        } label: {
            Image(systemName: "antenna.radiowaves.left.and.right")
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help(L("所有已配对的遥控器"))
    }
}

enum SettingsDeviceMenu {
    /// "断开  Apple Siri Remote  ●" / "连接  小米蓝牙语音遥控器（按键映射仅支持 Siri Remote）"
    static func title(for remote: PairedRemote) -> String {
        let verb: String = remote.connected ? L("断开") : L("连接")
        let dot: String = remote.connected ? "  ●" : ""
        let note: String = remote.isSiriRemote ? "" : L("（按键映射仅支持 Siri Remote）")
        return verb + "  " + remote.name + dot + note
    }
}

struct CompactLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) { configuration.icon.font(.system(size: 7)); configuration.title }
    }
}

struct ProfileBar: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        HStack(spacing: 8) {
            chip(id: "", title: L("默认"), icon: nil)
            ForEach(model.config.apps.keys.sorted(), id: \.self) { id in
                chip(id: id, title: model.config.apps[id]?.name ?? id, icon: Self.icon(for: id))
            }
            Spacer()
            if !model.selectedApp.isEmpty {
                Picker(L("触控板"), selection: Binding(
                    get: { model.config.apps[model.selectedApp]?.touchMode ?? "" },
                    set: { model.config.apps[model.selectedApp]?.touchMode = $0.isEmpty ? nil : $0 })) {
                    Text(L("跟随全局")).tag("")
                    ForEach(TouchController.Mode.allCases, id: \.rawValue) { Text($0.title).tag($0.rawValue) }
                }
                .frame(width: 180)
                Button(L("删除此方案"), role: .destructive) { model.removeSelectedApp() }
            }
            Button(L("为 App 创建键位方案…")) { pickApp() }
        }
    }

    private func chip(id: String, title: String, icon: NSImage?) -> some View {
        let on = model.selectedApp == id
        return Button { model.selectedApp = id } label: {
            HStack(spacing: 5) {
                if let icon { Image(nsImage: icon).resizable().frame(width: 16, height: 16) }
                Text(title).fontWeight(on ? .semibold : .regular)
            }
            .padding(.horizontal, 12).padding(.vertical, 5)
            .background(Capsule().fill(on ? Color.accentColor.opacity(0.15) : Color.secondary.opacity(0.08)))
            .overlay(Capsule().stroke(on ? Color.accentColor : Color.clear, lineWidth: 1.2))
            .foregroundStyle(on ? Color.accentColor : Color.primary)
        }
        .buttonStyle(.plain)
    }

    static func icon(for bundleID: String) -> NSImage? {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID).map { NSWorkspace.shared.icon(forFile: $0.path) }
    }

    private func pickApp() {
        let panel = NSOpenPanel()
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowedContentTypes = [.application]
        panel.prompt = L("创建方案")
        guard panel.runModal() == .OK, let url = panel.url, let id = Bundle(url: url)?.bundleIdentifier else { return }
        model.addApp(bundleID: id, name: FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: ""))
    }
}

// MARK: - Button card

struct ButtonCard: View {
    @ObservedObject var model: SettingsModel
    let button: RemoteButton
    let isSelected: Bool

    private var own: ButtonBinding? { model.binding(for: button) }
    private var inherited: Bool { !model.selectedApp.isEmpty && own == nil }
    private var effective: ButtonBinding? { own ?? (model.selectedApp.isEmpty ? nil : model.config.buttons[button.rawValue]) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: button.symbol).frame(width: 18)
                Text(button.shortTitle).font(.headline)
                if inherited { Text(L("沿用默认")).font(.caption2).foregroundStyle(.secondary) }
                Spacer()
                badge
            }
            if effective?.hold == .pushToTalk {
                Text(L("按住说话：按住期间把遥控器麦克风的声音送进「RemoteVoice Mic」，并按住 Fn 触发豆包语音输入。"))
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 6) {
                    GestureTile(model: model, button: button, title: L("长按"), path: \.hold, inherited: inherited)
                }
            } else {
                HStack(spacing: 6) {
                    GestureTile(model: model, button: button, title: L("单击"), path: \.tap, inherited: inherited)
                    GestureTile(model: model, button: button, title: L("双击"), path: \.doubleTap, inherited: inherited,
                                disabled: effective?.repeat == true)
                    GestureTile(model: model, button: button, title: L("长按"), path: \.hold, inherited: inherited,
                                disabled: effective?.repeat == true)
                }
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12).fill(isSelected ? Color.accentColor.opacity(0.07) : Color.secondary.opacity(0.06)))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(isSelected ? Color.accentColor : Color.secondary.opacity(0.15),
                                                           lineWidth: isSelected ? 1.5 : 1))
        .contentShape(Rectangle())
    }

    @ViewBuilder private var badge: some View {
        if effective?.hold != .pushToTalk {
            let repeating = effective?.repeat == true
            let on = model.selection == MapSelection(button: button, gesture: .whileHeld)
            Button { model.edit(MapSelection(button: button, gesture: .whileHeld)) } label: {
                Text(repeating ? L("按住时：重复单击动作") : L("按住时"))
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(Capsule().fill(repeating || on ? Color.accentColor.opacity(0.15) : Color.secondary.opacity(0.12)))
                    .overlay(Capsule().stroke(on ? Color.accentColor : .clear, lineWidth: 1.2))
                    .foregroundStyle(repeating || on ? Color.accentColor : Color.secondary)
            }
            .buttonStyle(.plain)
        }
    }
}

struct GestureTile: View {
    @ObservedObject var model: SettingsModel
    let button: RemoteButton
    let title: String
    let path: WritableKeyPath<ButtonBinding, Action?>
    let inherited: Bool
    var disabled = false

    private var gesture: MapGesture { path == \ButtonBinding.tap ? .tap : (path == \ButtonBinding.doubleTap ? .doubleTap : .hold) }
    private var action: Action? {
        (model.binding(for: button) ?? (inherited ? model.config.buttons[button.rawValue] : nil))?[keyPath: path]
    }

    var body: some View {
        let isSet = action != nil && action != Action.none
        let on = model.selection == MapSelection(button: button, gesture: gesture)
        Button { model.edit(MapSelection(button: button, gesture: gesture)) } label: {
            VStack(spacing: 3) {
                Text(title).font(.caption).foregroundStyle(.secondary)
                Text(disabled ? "—" : ActionText.short(action))
                    .font(.system(size: 13, weight: isSet ? .semibold : .regular))
                    .foregroundStyle(disabled ? Color.secondary : (isSet ? (inherited ? Color.accentColor.opacity(0.55) : Color.accentColor) : Color.secondary))
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .frame(maxWidth: .infinity, minHeight: 46)
            .background(RoundedRectangle(cornerRadius: 8).fill(on ? Color.accentColor.opacity(0.14) : Color.secondary.opacity(0.1)))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(on ? Color.accentColor : .clear, lineWidth: 1.5))
        }
        .buttonStyle(.plain)
        .disabled(disabled)
    }
}

// MARK: - Remote drawing (Siri Remote 3rd gen layout)

struct SiriRemoteDrawing: View {
    let selected: RemoteButton?
    let onSelect: (RemoteButton) -> Void

    // layout in a 180 × 640 canvas (points)
    private let width: CGFloat = 150
    private let height: CGFloat = 600
    private let padCenter = CGPoint(x: 75, y: 160)

    var body: some View {
        ZStack(alignment: .topLeading) {
            // body
            RoundedRectangle(cornerRadius: 34, style: .continuous)
                .fill(LinearGradient(colors: [Color(white: 0.62), Color(white: 0.86), Color(white: 0.74), Color(white: 0.6)],
                                     startPoint: .leading, endPoint: .trailing))
                .overlay(RoundedRectangle(cornerRadius: 34, style: .continuous).stroke(Color.white.opacity(0.6), lineWidth: 1))
                .shadow(color: .black.opacity(0.25), radius: 10, y: 6)
                .frame(width: width, height: height)

            // Siri side button (right edge)
            Capsule().fill(Color(white: 0.55))
                .frame(width: 5, height: 46)
                .offset(x: width - 1, y: 228)
            hotspot(.siri, at: CGPoint(x: width + 2, y: 251), size: CGSize(width: 18, height: 50)) { EmptyView() }

            // power
            roundButton(.power, at: CGPoint(x: 112, y: 42), diameter: 30, dark: false)

            // click pad: ring + center
            Circle().fill(Color(white: 0.12))
                .frame(width: 124, height: 124)
                .position(padCenter)
            Circle().stroke(Color(white: 0.3), lineWidth: 1)
                .frame(width: 66, height: 66)
                .position(padCenter)
            hotspot(.up, at: CGPoint(x: 75, y: 113), size: CGSize(width: 44, height: 28)) { arrow("chevron.up") }
            hotspot(.down, at: CGPoint(x: 75, y: 207), size: CGSize(width: 44, height: 28)) { arrow("chevron.down") }
            hotspot(.left, at: CGPoint(x: 28, y: 160), size: CGSize(width: 28, height: 44)) { arrow("chevron.left") }
            hotspot(.right, at: CGPoint(x: 122, y: 160), size: CGSize(width: 28, height: 44)) { arrow("chevron.right") }
            hotspot(.select, at: padCenter, size: CGSize(width: 60, height: 60)) { EmptyView() }

            // back / TV
            roundButton(.back, at: CGPoint(x: 43, y: 268), diameter: 44)
            roundButton(.tv, at: CGPoint(x: 107, y: 268), diameter: 44)
            // play-pause / mute
            roundButton(.playPause, at: CGPoint(x: 43, y: 330), diameter: 44)
            roundButton(.mute, at: CGPoint(x: 43, y: 392), diameter: 44)
            // volume rocker
            Capsule().fill(Color(white: 0.12))
                .frame(width: 44, height: 106)
                .position(x: 107, y: 361)
            hotspot(.volumeUp, at: CGPoint(x: 107, y: 333), size: CGSize(width: 44, height: 48)) { icon("plus") }
            hotspot(.volumeDown, at: CGPoint(x: 107, y: 389), size: CGSize(width: 44, height: 48)) { icon("minus") }
        }
        .frame(width: 180, height: height + 20, alignment: .topLeading)
    }

    private func arrow(_ name: String) -> some View {
        Image(systemName: name).font(.system(size: 11, weight: .bold)).foregroundStyle(Color(white: 0.55))
    }

    private func icon(_ name: String) -> some View {
        Image(systemName: name).font(.system(size: 15, weight: .semibold)).foregroundStyle(.white)
    }

    private func roundButton(_ button: RemoteButton, at point: CGPoint, diameter: CGFloat, dark: Bool = true) -> some View {
        let glyph: String = {
            switch button {
            case .back: return "chevron.left"
            case .tv: return "tv"
            case .playPause: return "playpause.fill"
            case .mute: return "speaker.slash.fill"
            case .power: return "power"
            default: return button.symbol
            }
        }()
        return ZStack {
            Circle().fill(dark ? Color(white: 0.12) : Color(white: 0.78))
                .overlay(Circle().stroke(Color.black.opacity(dark ? 0.0 : 0.25), lineWidth: 1))
            Image(systemName: glyph)
                .font(.system(size: diameter * 0.32, weight: .semibold))
                .foregroundStyle(dark ? Color.white : Color(white: 0.25))
            if selected == button { Circle().stroke(Color.accentColor, lineWidth: 2.5) }
        }
        .frame(width: diameter, height: diameter)
        .contentShape(Circle())
        .onTapGesture { onSelect(button) }
        .mapAnchor("dot.\(button.rawValue)")
        .position(point)
    }

    private func hotspot<Content: View>(_ button: RemoteButton, at point: CGPoint, size: CGSize,
                                        @ViewBuilder content: () -> Content) -> some View {
        ZStack {
            content()
            if selected == button {
                RoundedRectangle(cornerRadius: min(size.width, size.height) / 2)
                    .stroke(Color.accentColor, lineWidth: 2.5)
            }
        }
        .frame(width: size.width, height: size.height)
        .contentShape(Rectangle())
        .onTapGesture { onSelect(button) }
        .mapAnchor("dot.\(button.rawValue)")
        .position(point)
    }
}

// MARK: - Photo-based remote (Resources/siri-remote.png, falls back to the drawing)

struct RemoteIllustration: View {
    let selected: RemoteButton?
    let onSelect: (RemoteButton) -> Void

    /// Dev/docs: `--no-photo` forces the drawn remote (README screenshots must not contain Apple's photo).
    static let photo: NSImage? = CommandLine.arguments.contains("--no-photo") ? nil
        : Bundle.main.url(forResource: "siri-remote", withExtension: "png").flatMap(NSImage.init(contentsOf:))

    var body: some View {
        if let photo = Self.photo {
            SiriRemotePhoto(image: photo, selected: selected, onSelect: onSelect)
        } else {
            SiriRemoteDrawing(selected: selected, onSelect: onSelect)
        }
    }
}

struct SiriRemotePhoto: View {
    let image: NSImage
    let selected: RemoteButton?
    let onSelect: (RemoteButton) -> Void

    private let width: CGFloat = 170
    private var height: CGFloat { width * image.size.height / max(image.size.width, 1) }

    /// Button centres as fractions of the photo (measured on the cropped 255 × 959 image), plus hotspot size
    /// as a fraction of the photo width.
    private let spots: [(RemoteButton, CGFloat, CGFloat, CGFloat)] = [
        (.power, 0.792, 0.056, 0.19),
        (.up, 0.490, 0.110, 0.24), (.down, 0.490, 0.312, 0.24),
        (.left, 0.118, 0.211, 0.20), (.right, 0.863, 0.211, 0.20),
        (.select, 0.490, 0.212, 0.47),
        (.back, 0.290, 0.380, 0.34), (.tv, 0.702, 0.380, 0.34),
        (.playPause, 0.290, 0.486, 0.34), (.mute, 0.290, 0.593, 0.34),
        (.volumeUp, 0.702, 0.487, 0.32), (.volumeDown, 0.702, 0.592, 0.32),
        (.siri, 0.984, 0.184, 0.10),
    ]

    var body: some View {
        ZStack(alignment: .topLeading) {
            Image(nsImage: image)
                .resizable()
                .interpolation(.high)
                .frame(width: width, height: height)
                .shadow(color: .black.opacity(0.25), radius: 10, y: 6)
            ForEach(spots, id: \.0) { button, x, y, size in
                let d = width * size
                ZStack {
                    Circle().fill(Color.white.opacity(0.001))
                    if selected == button { Circle().stroke(Color.accentColor, lineWidth: 3) }
                }
                .frame(width: button == .siri ? 14 : d, height: button == .siri ? 44 : d)
                .contentShape(Rectangle())
                .onTapGesture { onSelect(button) }
                .help(button.shortTitle)
                .mapAnchor("dot.\(button.rawValue)")
                .position(x: x * width, y: y * height)
            }
        }
        .frame(width: width + 10, height: height, alignment: .topLeading)
    }
}
