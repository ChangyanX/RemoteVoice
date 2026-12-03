import Foundation

// Simple two-language UI: Chinese source strings are the keys; `L("…")` returns English when the UI language
// is English. Interpolations become "%@" in the key, e.g. L("约 \(h) 小时后过期") → key "约 %@ 小时后过期".

enum AppLanguage: String, CaseIterable {
    case system, zh, en

    static let defaultsKey = "language"

    static var current: AppLanguage {
        get { AppLanguage(rawValue: UserDefaults.standard.string(forKey: defaultsKey) ?? "") ?? .system }
        set {
            UserDefaults.standard.set(newValue.rawValue, forKey: defaultsKey)
            NotificationCenter.default.post(name: .appLanguageChanged, object: nil)
        }
    }

    /// In-memory override (README screenshots: `--lang en|zh`), never saved.
    static var override: AppLanguage? = {
        guard let i = CommandLine.arguments.firstIndex(of: "--lang"), i + 1 < CommandLine.arguments.count else { return nil }
        return AppLanguage(rawValue: CommandLine.arguments[i + 1])
    }()

    static var isEnglish: Bool {
        switch override ?? current {
        case .zh: return false
        case .en: return true
        case .system: return !(Locale.preferredLanguages.first ?? "en").hasPrefix("zh")
        }
    }

    /// Shown in both languages so it can always be found.
    var menuTitle: String {
        switch self {
        case .system: return "跟随系统 / System"
        case .zh: return "中文"
        case .en: return "English"
        }
    }
}

extension Notification.Name {
    static let appLanguageChanged = Notification.Name("RemoteVoice.appLanguageChanged")
}

struct LocalizedText: ExpressibleByStringInterpolation {
    var key: String
    var args: [String] = []

    init(stringLiteral value: String) { key = value }

    init(stringInterpolation: Interpolation) {
        key = stringInterpolation.key
        args = stringInterpolation.args
    }

    struct Interpolation: StringInterpolationProtocol {
        var key = ""
        var args: [String] = []
        init(literalCapacity: Int, interpolationCount: Int) {}
        mutating func appendLiteral(_ literal: String) { key += literal }
        mutating func appendInterpolation<T>(_ value: T) {
            key += "%@"
            args.append("\(value)")
        }
    }
}

func L(_ text: LocalizedText) -> String {
    let template = AppLanguage.isEnglish ? (English.table[text.key] ?? text.key) : text.key
    guard !text.args.isEmpty else { return template }
    var result = ""
    var args = text.args[...]
    var rest = template[...]
    while let range = rest.range(of: "%@") {
        result += rest[..<range.lowerBound]
        result += args.popFirst() ?? ""
        rest = rest[range.upperBound...]
    }
    return result + rest
}

enum English {
    static let table: [String: String] = [
        // categories
        "全部": "All", "常用按键": "Common keys", "自定义快捷键": "Custom shortcut", "系统与媒体": "System & media",
        "输入文字": "Type text", "组合动作": "Macros", "打开 App": "Open app", "打开网址": "Open URL",
        "触控板与鼠标": "Touchpad & mouse", "运行命令": "Run command", "语音": "Voice",
        // key presets
        "回车": "Return", "⌘ 回车": "⌘ Return", "⇧ 回车": "⇧ Return", "空格": "Space", "退格": "Backspace", "向后删除（Delete）": "Forward Delete", "全部删除": "Delete all",
        "复制": "Copy", "粘贴": "Paste", "剪切": "Cut", "全选": "Select all", "撤销": "Undo", "重做": "Redo",
        "查找": "Find", "保存": "Save", "删除到行首": "Delete to line start", "关闭窗口": "Close window",
        "退出 App": "Quit app", "最小化窗口": "Minimize window", "切换全屏": "Toggle full screen",
        "新标签页": "New tab", "上一个标签页": "Previous tab", "下一个标签页": "Next tab",
        "切换同 App 窗口": "Cycle app windows", "隐藏 App": "Hide app", "新窗口": "New window",
        "向上翻页": "Page up", "向下翻页": "Page down", "滚到顶部": "Scroll to top", "滚到底部": "Scroll to bottom",
        // system & media
        "切换 App": "Switch app", "调度中心": "Mission Control", "App 窗口": "App windows",
        "左边的桌面": "Space to the left", "右边的桌面": "Space to the right", "显示桌面": "Show desktop",
        "聚焦搜索": "Spotlight", "截屏（选区）": "Screenshot (selection)", "截屏（全屏）": "Screenshot (full screen)",
        "截屏（窗口）": "Screenshot (window)", "截屏 / 录屏工具栏": "Screenshot / recording toolbar",
        "全屏截到剪贴板": "Full screen → clipboard", "选区截到剪贴板": "Selection → clipboard",
        "窗口截到剪贴板": "Window → clipboard", "锁定屏幕": "Lock screen",
        "播放 / 暂停": "Play / Pause", "播放/暂停": "Play/Pause", "上一首": "Previous track", "下一首": "Next track",
        "音量 +": "Volume +", "音量 −": "Volume −", "静音": "Mute", "亮度 +": "Brightness +", "亮度 −": "Brightness −",
        "音量+": "Volume+", "音量−": "Volume−", "亮度+": "Brightness+", "亮度−": "Brightness−",
        // mouse / touch / voice
        "鼠标左键": "Left click", "鼠标右键（菜单）": "Right click (menu)", "鼠标右键": "Right click",
        "鼠标中键": "Middle click", "中键": "Middle", "切换触控板模式": "Cycle touchpad mode",
        "触控板：光标": "Touchpad: cursor", "触控板：滚动": "Touchpad: scroll", "触控板：滑动手势": "Touchpad: swipe",
        "触控板：关闭": "Touchpad: off", "触控板：": "Touchpad: ", "触控板：%@": "Touchpad: %@",
        "按住说话（遥控器麦克风）": "Hold to talk (remote mic)", "按住说话": "Hold to talk",
        "打开 RemoteVoice": "Open RemoteVoice", "打开 ": "Open ", "打开 %@": "Open %@",
        // action picker
        "这个按键在「%@」方案里沿用默认设置；在这里修改后只对该 App 生效。":
            "This button uses the default mapping in the “%@” profile; changes here apply to that app only.",
        "自动保存": "Auto-save", "禁用此动作": "Disable this action", "清除设置": "Clear setting",
        "恢复沿用默认": "Use default again", "输入一段文字": "Type a piece of text",
        "例如：常用回复、邮箱签名…": "e.g. a canned reply or email signature…",
        "管理组合动作…": "Manage macros…", "%@（%@ 步）": "%@ (%@ steps)",
        "还没有组合动作，点「管理组合动作…」新建。": "No macros yet — click “Manage macros…” to create one.",
        "打开一个网址": "Open a URL", "选择其他 App…": "Choose another app…", "运行 shell 命令": "Run a shell command",
        "例如：open -a Terminal ~/Documents": "e.g. open -a Terminal ~/Documents",
        "选择按住时的行为": "Choose what happens while held", "重复单击动作：%@": "Repeat single-press action: %@",
        "按住后每隔一小段时间重复执行单击动作，松开停止。适合方向键、音量。开启后双击和长按不生效。":
            "Repeats the single-press action while held; release to stop. Good for arrows and volume. Double press and long press are disabled.",
        "不重复（区分单击 / 双击 / 长按）": "Don't repeat (single / double / long press)",
        "按住超过「长按时长」执行长按动作；设置了双击时，单击会稍等片刻再执行。":
            "Holding longer than the long-press time runs the long-press action; when a double press is set, single press waits briefly.",
        "按键速度": "Button speed", "所有按键共用这些识别时间。": "All buttons share these recognition times.",
        "双击间隔": "Double-press window", "长按时长": "Long-press time", "连发延迟": "Repeat delay",
        "连发间隔": "Repeat interval",
        // macros page
        "保存后，到「按键映射」里给按键选择「组合动作」即可使用。":
            "After saving, go to Button Mapping and choose the macro for a button.",
        "搜索组合动作": "Search macros", "%@ 步": "%@ steps", "新建": "New", "删除": "Delete", "名称": "Name",
        "测试运行": "Test run", "2 秒后在当前最前面的 App 里执行，方便切回去观察效果":
            "Runs in the frontmost app after 2 seconds, so you can switch back and watch",
        "按回车或点别处保存名称": "Press Return or click elsewhere to save the name",
        "名称不能为空": "Name can't be empty", "已经有同名的组合动作": "A macro with this name already exists",
        "添加步骤": "Add step", "添加等待": "Add delay", "被以下按键使用": "Used by",
        "还没有按键使用它": "No button uses it yet", "选择或新建一个组合动作": "Select or create a macro",
        "新的组合动作": "New macro", " 副本": " copy", "单击": "Single press", "双击": "Double press",
        "长按": "Long press", "默认方案": "Default mapping", "触控板 · 滑动 %@": "Touchpad · swipe %@",
        // button names
        "按住时": "While held", "上键": "Up", "下键": "Down", "左键": "Left", "右键": "Right",
        "确定键（按下触控板）": "Select (press clickpad)", "返回键": "Back", "TV 键": "TV", "静音键": "Mute",
        "Siri 语音键": "Siri (voice)", "电源键": "Power", "方向 上": "Up", "方向 下": "Down", "方向 左": "Left",
        "方向 右": "Right", "中心键 / 按下触控板": "Select / press clickpad", "返回 <": "Back <", "Siri 侧键": "Siri button",
        // action text
        "无动作": "No action", "输入「%@」": "Type “%@”", "组合动作 %@ 步": "Macro, %@ steps", "等待 %@ms": "Wait %@ms",
        "等待 %@ ms": "Wait %@ ms", "快捷键 %@": "Shortcut %@", "媒体键 %@": "Media key %@", "命令 %@": "Command %@",
        "宏（%@ 步）": "Macro (%@ steps)", "触控板 %@": "Touchpad %@", "%@ 点击": "%@ click",
        "组合动作「%@」": "Macro “%@”",
        // map page
        "按键映射": "Button Mapping", "点击按键卡片里的「单击 / 双击 / 长按」进行设置":
            "Click Single / Double / Long press on a button card to change it",
        "启用按键映射": "Custom buttons", "遥控器": "Remote", "已连接": "Connected", "第三代 · A2854": "3rd gen · A2854",
        "未连接": "Not connected", "遥控器麦克风": "Remote microphone", "默认": "Default", "触控板": "Touchpad",
        "跟随全局": "Follow global", "删除此方案": "Delete this profile", "为 App 创建键位方案…": "New profile for an app…",
        "创建方案": "Create profile", "沿用默认": "Uses default",
        "按住说话：按住期间把遥控器麦克风的声音送进「RemoteVoice Mic」，并按住 Fn 触发豆包语音输入。":
            "Hold to talk: while held, the remote's microphone feeds “RemoteVoice Mic” and Fn is held to trigger Doubao voice input.",
        "按住时：重复单击动作": "While held: repeat single press",
        // mic stream / audio errors
        "缺少 libopus（brew install opus）": "libopus is missing (brew install opus)",
        "没有收到蓝牙数据：检查蓝牙调试描述文件是否已安装": "No Bluetooth data — check that the Bluetooth logging profile is installed",
        "授权失败（external form）": "Authorization failed (external form)",
        "授权服务无法校验 App（App 不能放在「文稿」等受保护文件夹）":
            "The authorization service can't verify the app (it must not be inside Documents or other protected folders)",
        "授权被拒绝（%@）": "Authorization denied (%@)", "连接断开，%@ 秒后重连": "Disconnected, reconnecting in %@ s",
        "需要安装苹果蓝牙调试描述文件": "Apple's Bluetooth logging profile is required",
        "蓝牙抓包授权被拒绝：请检查授权规则（app/scripts/auth-*.sh）": "Bluetooth capture authorization was rejected — check the authorization rule (app/scripts/auth-*.sh)",
        "找不到虚拟麦克风 %@": "Virtual microphone %@ not found", "无法切换到虚拟麦克风（%@）": "Can't switch to the virtual microphone (%@)",
        "音频引擎启动失败：%@": "Audio engine failed to start: %@", "启动中…": "Starting…",
        "虚拟麦克风无响应：请重启音频服务（sudo launchctl kickstart -k system/com.apple.audio.coreaudiod）":
            "Virtual microphone not responding — restart Core Audio (sudo launchctl kickstart -k system/com.apple.audio.coreaudiod)",
        // config
        "未知按键名：%@；可用：%@": "Unknown button name: %@; valid names: %@",
        "配置文件有误，继续使用上一份：%@": "Config file has errors, still using the previous one: %@",
        // editor
        "未设置": "Not set", "快捷键": "Shortcut", "媒体键": "Media key", "运行组合动作": "Run macro", "等待": "Wait",
        "宏（多步）": "Macro (inline steps)", "触控板模式": "Touchpad mode", "鼠标点击": "Mouse click",
        "Bundle ID 或 .app 路径": "Bundle ID or .app path", "选择…": "Choose…", "例如：open -a Terminal": "e.g. open -a Terminal",
        "要输入的文字": "Text to type", "循环切换": "Cycle", "JSON 有误，尚未保存": "Invalid JSON, not saved",
        "每一步是一个动作，可用 {\"type\":\"delay\",\"ms\":200} 等待": "Each step is an action; use {\"type\":\"delay\",\"ms\":200} to wait",
        "例如 cmd+shift+4": "e.g. cmd+shift+4", "请按下组合键…": "Press a shortcut…", "录制": "Record",
        // settings / old tabs
        "状态与权限": "Status & permissions", "方案": "Profile", "默认（所有 App）": "Default (all apps)",
        "添加 App…": "Add app…", "此 App 的触控板模式": "Touchpad mode for this app",
        "未勾选「自定义」的按键沿用默认方案": "Buttons without “Custom” use the default mapping", "添加": "Add",
        "自定义": "Custom", "按住连发": "Repeat while held",
        "按住时重复执行「单击」动作（适合方向键、音量）；开启后双击/长按不生效":
            "Repeats the single-press action while held (arrows, volume); disables double/long press",
        "沿用默认：": "Default: ",
        // touch
        "默认模式": "Default mode", "电源键默认用来循环切换模式；也可以给任意按键设置「触控板模式」动作。":
            "The Power button cycles modes by default; any button can be given a “Touchpad mode” action.",
        "光标": "Cursor", "指针速度": "Pointer speed", "加速度": "Acceleration", "轻点触控板即点击": "Tap to click",
        "表情与符号": "Emoji & symbols",
        "表情": "Emoji",
        "符号": "Symbols",
        "点赞": "Thumbs up",
        "笑哭": "Tears of joy",
        "笑到打滚": "ROFL",
        "微笑": "Smile",
        "大哭": "Crying",
        "尴尬": "Sweat smile",
        "思考": "Thinking",
        "拜托 / 谢谢": "Please / thanks",
        "鼓掌": "Clap",
        "庆祝": "Party",
        "爱心": "Heart",
        "火": "Fire",
        "加油": "Strong",
        "飞吻": "Kiss",
        "无语": "Upside-down",
        "表情面板（系统）": "Emoji viewer (system)",
        "对勾": "Check",
        "叉": "Cross",
        "右箭头": "Right arrow",
        "左箭头": "Left arrow",
        "上箭头": "Up arrow",
        "下箭头": "Down arrow",
        "省略号": "Ellipsis",
        "破折号": "Em dash",
        "间隔号": "Middle dot",
        "度": "Degree",
        "乘号": "Times",
        "除号": "Divide",
        "约等于": "Approximately",
        "不等于": "Not equal",
        "小于等于": "Less or equal",
        "大于等于": "Greater or equal",
        "正负": "Plus-minus",
        "人民币": "Yuan",
        "欧元": "Euro",
        "版权": "Copyright",
        "表情包图片": "Sticker images",
        "添加图片…": "Add images…",
        "打开文件夹": "Open folder",
        "重新读取文件夹": "Reload folder",
        "把图片（PNG、GIF、JPG…）放进表情包文件夹，或点「添加图片…」。按下按键时图片会被粘贴到当前输入框。": "Put images (PNG, GIF, JPG…) into the stickers folder, or click “Add images…”. Pressing the button pastes the image into the current text field.",
        "粘贴后按回车发送": "Press Return after pasting to send",
        "粘贴时会临时占用剪贴板，约 1.5 秒后恢复原来的内容。": "Pasting uses the clipboard briefly; its previous contents come back after about 1.5 s.",
        "发送图片「%@」": "Send image “%@”",
        "发送图片": "Send image",
        "回车发送": "Return to send",
        "移动指针后 1 秒内按下触控板 = 鼠标点击（可拖拽）；其余时候按下 = 确定键，执行它的映射（例如回车发送消息）。": "Pressing the clickpad within 1 s of moving the pointer is a mouse click (drag works); any other press is Select and runs its mapping (e.g. Return to send a message).",
        "滚动": "Scroll", "滚动速度": "Scroll speed", "自然滚动（内容跟随手指）": "Natural scrolling (content follows finger)",
        "滑动手势": "Swipe", "上划": "Swipe up", "下划": "Swipe down", "左划": "Swipe left", "右划": "Swipe right",
        "关闭": "Off",
        "两次按下的最大间隔；越短单击反应越快": "Max gap between two presses; shorter makes single press faster",
        "按住超过这个时间算长按": "Holding longer than this counts as a long press",
        "开启连发的按键，按住后多久开始重复": "How long a repeating button waits before repeating",
        "重复的速度": "How fast it repeats",
        // status
        "运行状态": "Status", "操作": "Actions", "重新连接遥控器麦克风": "Reconnect remote microphone",
        "下载蓝牙调试描述文件…": "Download Bluetooth logging profile…", "辅助功能设置…": "Accessibility settings…",
        "输入监控设置…": "Input Monitoring settings…", "在 Finder 中显示配置文件": "Show config file in Finder",
        "打开日志": "Open log", "开机自动启动": "Launch at login", "恢复默认按键配置": "Restore default mapping",
        "RemoteVoice 设置": "RemoteVoice Settings", "语言": "Language",
        "未安装（遥控器麦克风不可用）": "Not installed (remote microphone unavailable)",
        "可能已过期，请重新安装": "Probably expired, please reinstall",
        "RemoteVoice 描述文件 · 长期有效 ✅": "RemoteVoice profile · no expiry ✅",
        "安装蓝牙调试描述文件…": "Install Bluetooth tracing profile…",
        "安装 / 修复组件（驱动 + 授权）…": "Install / repair components (driver + authorization)…",
        "RemoteVoice Mic 驱动": "RemoteVoice Mic driver",
        "已安装 ✅": "Installed ✅",
        "未安装": "Not installed",
        "这个版本没有内置安装组件，请按 docs/SETUP.md 手动安装。": "This build has no bundled components; install them manually as described in docs/SETUP.md.",
        "已取消": "Cancelled",
        "组件安装失败": "Component setup failed",
        "驱动和授权已安装": "Driver and authorization installed",
        "RemoteVoice 将重新启动。": "RemoteVoice will restart.",
        "接下来会打开蓝牙调试描述文件：在「系统设置 → 通用 → 设备管理」里双击它并点「安装」。RemoteVoice 将重新启动。": "The Bluetooth tracing profile opens next: in System Settings → General → Device Management, double-click it and click Install. RemoteVoice will restart.",
        "欢迎使用 RemoteVoice": "Welcome to RemoteVoice",
        "要用遥控器麦克风说话，需要安装 RemoteVoice Mic 虚拟麦克风驱动并设置蓝牙授权（需要输入一次管理员密码），然后安装蓝牙调试描述文件。现在安装吗？": "To talk through the remote's microphone, RemoteVoice installs the RemoteVoice Mic virtual microphone driver and sets up Bluetooth authorization (one admin password), then the Bluetooth tracing profile. Install now?",
        "安装": "Install",
        "以后再说": "Later",
        "请把 RemoteVoice 移到「应用程序」文件夹": "Move RemoteVoice to the Applications folder",
        "从磁盘映像、下载、文稿或桌面文件夹里运行时，遥控器麦克风无法授权。请把 RemoteVoice 拖到「应用程序」文件夹后再打开。": "The remote microphone cannot be authorized while RemoteVoice runs from the disk image or the Downloads, Documents or Desktop folder. Drag RemoteVoice to Applications and open it from there.",
        "约 %@ 天 %@ 小时后过期": "Expires in about %@ d %@ h", "约 %@ 小时后过期 ⚠️": "Expires in about %@ h ⚠️",
        // menu bar
        "SayAll（借用）": "SayAll (borrowed)", "未启动": "Not started", "连接中…": "Connecting…",
        "等待授权（请在弹窗中输入密码）": "Waiting for authorization (enter your password in the dialog)",
        "已授权，等待数据（约 10 秒）": "Authorized, waiting for data (~10 s)", "就绪 ✅": "Ready ✅",
        "已连接 ✅": "Connected ✅",
        "断开": "Disconnect", "连接": "Connect", "所有已配对的遥控器": "All paired remotes",
        "断开这个遥控器的蓝牙连接（按遥控器任意键或点「连接」可重新连上）": "Disconnect this remote over Bluetooth (press any button on it or click Connect to reconnect)",
        "重新连接这个遥控器": "Reconnect this remote",
        "没有找到已配对的遥控器（需要蓝牙权限）": "No paired remotes found (Bluetooth permission needed)",
        "（按键映射仅支持 Siri Remote）": " (button mapping supports the Siri Remote only)",
        "打开蓝牙设置…": "Open Bluetooth settings…",
        "连接「%@」失败：按一下遥控器上的任意键唤醒它再试": "Couldn't connect “%@” — press any button on it to wake it, then try again",
        "断开「%@」失败": "Couldn't disconnect “%@”",
        "遥控器（蓝牙）": "Remotes (Bluetooth)", "遥控器电量": "Remote battery", "遥控器电量：%@": "Remote battery: %@",
        "遥控器电量低：%@%": "Remote battery low: %@%", "%@% · 充电中": "%@% · charging", "%@% · 已接电源": "%@% · plugged in", "遥控器：%@": "Remote: %@", "遥控器麦克风：%@": "Remote microphone: %@",
        "蓝牙调试描述文件：%@": "Bluetooth logging profile: %@", "虚拟麦克风：%@": "Virtual microphone: %@",
        "🎙 正在收音…": "🎙 Listening…", "按键方案：%@": "Button profile: %@",
        "已暂停（遥控器按系统默认工作）": "Paused (remote uses macOS defaults)", "最近按键：%@": "Last button: %@",
        "暂停按键映射": "Pause button mapping", "设置…": "Settings…", "编辑配置文件（JSON）…": "Edit config file (JSON)…",
        "重新载入配置": "Reload config", "导出遥控器设置…": "Export remote settings…",
        "导入遥控器设置…": "Import remote settings…", "导出遥控器设置": "Export remote settings",
        "导入遥控器设置": "Import remote settings", "已导出": "Exported", "导出失败": "Export failed",
        "设置已保存到「%@」。": "Settings saved to “%@”.", "无法导入": "Can't import",
        "文件不是有效的 RemoteVoice 设置：%@": "The file isn't valid RemoteVoice settings: %@",
        "用这个文件替换当前所有遥控器设置？": "Replace all current remote settings with this file?",
        "文件内容：%@。当前设置会先自动备份到设置文件夹。": "File contains: %@. Your current settings are backed up to the settings folder first.",
        "替换": "Replace", "取消": "Cancel", "已导入": "Imported",
        "%@ 个按键 · %@ 个 App 方案 · %@ 个组合动作": "%@ buttons · %@ app profiles · %@ macros",
        "这个文件来自更新版本的 RemoteVoice（格式 %@），请先升级 App": "This file comes from a newer RemoteVoice (format %@); please update the app first", "辅助功能权限：%@": "Accessibility: %@", "输入监控权限：%@": "Input Monitoring: %@",
        "已授权 ✅": "Granted ✅", "未授权 — 点此打开设置": "Not granted — click to open Settings",
        "退出 RemoteVoice": "Quit RemoteVoice", "关于 RemoteVoice": "About RemoteVoice",
        "隐藏 RemoteVoice": "Hide RemoteVoice", "隐藏其他": "Hide Others", "全部显示": "Show All", "编辑": "Edit",
        "窗口": "Window", "最小化": "Minimize", "在 Dock 中显示": "Show in Dock", "蓝牙调试描述文件": "Bluetooth logging profile", "虚拟麦克风": "Virtual microphone",
        "已连接 · %@": "Connected · %@", "开启": "On", "已暂停": "Paused", "辅助功能权限": "Accessibility",
        "未授权": "Not granted", "输入监控权限": "Input Monitoring", "配置": "Config", "正常": "OK",
    ]
}
