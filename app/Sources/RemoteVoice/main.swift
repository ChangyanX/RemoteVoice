import AppKit

/// Menu-bar app: wires remote buttons, remote microphone stream, push-to-talk and status display.
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    /// Our own driver first; SayAll's loopback driver as a fallback.
    static let virtualMicCandidates = [("RemoteVoiceMic_UID", "RemoteVoice Mic"), ("MiRemoteV2ch_UID", "SayAll（借用）")]
    static let virtualMic = virtualMicCandidates.first { VirtualMicOutput.deviceID(forUID: $0.0) != nil }
        ?? virtualMicCandidates[0]
    static let virtualMicUID = virtualMic.0

    private let core = DispatchQueue(label: "RemoteVoice.core", qos: .userInteractive)
    private var statusItem: NSStatusItem!
    private let remote = RemoteHID()
    private lazy var mic = VirtualMicOutput(deviceUID: Self.virtualMicUID)
    private lazy var stream = RemoteMicStream(queue: core)
    private lazy var ptt = PushToTalk(queue: core, mic: mic)
    private let configStore = ConfigStore()
    private let gestures = GestureEngine()
    private let actions = ActionRunner()
    private let touch = TouchController()
    private let touchInput = TouchInput()
    private let hud = HUD()
    private let wheel = EmojiWheel()
    private let batteryMonitor = RemoteBatteryMonitor()
    private lazy var settings: SettingsWindowController = {
        let model = SettingsModel(store: configStore) { [weak self] in self?.statusLines() ?? [] }
        model.actions = [
            "reconnectMic": { [weak self] in self?.stream.restart() },
            "openProfilePage": { BluetoothProfileStatus.installOwnProfile() },
            "installComponents": { [weak self] in self?.installComponents() },
            "exportSettings": { [weak self] in self?.exportSettings() },
            "importSettings": { [weak self] in self?.importSettings() },
            "openAccessibility": { Permissions.openAccessibilitySettings() },
            "openInputMonitoring": { Permissions.openInputMonitoringSettings() },
        ]
        model.perform = { [weak self] action in self?.actions.perform(action) }
        model.battery = { [weak self] in self?.batteryMonitor.battery }
        model.mappingEnabled = { [weak self] in self?.mappingEnabled ?? true }
        model.setMappingEnabled = { [weak self] on in
            guard let self, on != self.mappingEnabled else { return }
            self.toggleMapping()
        }
        return SettingsWindowController(model: model)
    }()
    private var lastGesture: String?
    private var selectIsClick = false   // the current clickpad press is a mouse click
    private var mappingEnabled: Bool {
        get { !UserDefaults.standard.bool(forKey: "mappingPaused") }
        set { UserDefaults.standard.set(!newValue, forKey: "mappingPaused") }
    }

    // UI-facing state (main thread)
    private var micState: RemoteMicStream.State = .idle
    private var pttActive = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        if CommandLine.arguments.contains("--docs") {
            // Docs preview for README screenshots: light, default mapping, drawn remote (`--no-photo`),
            // optional `--lang en`. No remote, audio, Bluetooth or key suppression; the user's config is
            // never read or written, so it can run next to the real instance.
            NSApp.appearance = NSAppearance(named: .aqua)
            var docsConfig = RemoteConfig.default
            if AppLanguage.isEnglish {
                docsConfig.macros = [NamedMacro(name: "Open Claude website", steps: [.openURL("https://claude.ai")]),
                                     NamedMacro(name: "Select all & copy", steps: [.key("cmd+a"), .delay(80), .key("cmd+c")])]
                docsConfig.apps["com.apple.Terminal"]?.name = "Claude Code (Terminal)"
            }
            configStore.useInMemory(docsConfig)
            settings.titleOverride = "RemoteVoice — DOCS PREVIEW (for README screenshots)"
            settings.show()
            return
        }
        MainMenu.install(target: self, settings: #selector(openSettings))
        NotificationCenter.default.addObserver(forName: .appLanguageChanged, object: nil, queue: .main) { [weak self] _ in
            guard let self else { return }
            MainMenu.install(target: self, settings: #selector(self.openSettings))
        }
        Log.info("RemoteVoice \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") ?? "dev") starting")
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
        updateIcon()

        Log.info("permissions: accessibility=\(Permissions.accessibility) inputMonitoring=\(Permissions.inputMonitoring)")
        Permissions.requestAll()
        mic.startInBackground { [weak self] in self?.updateIcon() }

        // Mapping engine
        gestures.currentBundleID = { NSWorkspace.shared.frontmostApplication?.bundleIdentifier }
        gestures.perform = { [weak self] action in self?.actions.perform(action) }
        gestures.pushToTalk = { [weak self] down in
            guard let self else { return }
            self.core.async { down ? self.ptt.press() : self.ptt.release() }
        }
        gestures.emojiWheel = { [weak self] open in
            guard let self else { return }
            if open {
                self.wheel.open(self.configStore.config.emojiWheel)
                self.touch.capture { [weak self] dx, dy in self?.wheel.steer(dx: dx, dy: dy) }
            } else {
                self.touch.capture(nil)
                // let the last steer land on main before picking
                DispatchQueue.main.async { self.wheel.close() }
            }
        }
        wheel.onPick = { [weak self] emoji in self?.actions.perform(.text(emoji)) }
        gestures.onGesture = { [weak self] button, gesture in
            self?.lastGesture = "\(button.rawValue) · \(gesture)"
            Log.info("gesture \(button.rawValue) \(gesture)")
        }
        actions.touchMode = { [weak self] name in
            guard let self else { return }
            let mode = self.touch.setMode(name)
            self.hud.show(L("触控板：\(mode.title)"))
        }
        touch.onSwipe = { [weak self] action in self?.actions.perform(action) }
        actions.macros = { [weak self] in self?.configStore.config.macros ?? [] }
        actions.openRemoteVoice = { [weak self] in self?.settings.show() }
        TouchInput.onFrame = { [weak self] frame in self?.touch.handle(frame) }
        if touchInput == nil { Log.info("touch: MultitouchSupport unavailable") }
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] _ in
            self?.applyAppTouchMode()
        }
        configStore.onChange = { [weak self] config in
            self?.gestures.config = config
            self?.touch.config = config.touch
            self?.applyAppTouchMode()
        }
        configStore.load()

        remote.onConnectionChange = { [weak self] connected in
            guard let self else { return }
            if connected {
                DispatchQueue.main.asyncAfter(deadline: .now() + 3) { self.batteryMonitor.refresh() }
                ButtonSuppressor.apply(self.mappingEnabled)
                // the multitouch device appears a moment after the HID interface
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { self.touchInput?.attach() }
            }
            else { self.gestures.reset(); self.core.async { self.ptt.forceRelease() } }
            self.updateIcon()
        }
        remote.onButton = { [weak self] button, down in
            guard let self, self.mappingEnabled else { return }
            if button == .select {
                // cursor mode: pressing right after pointing = mouse button (drag-and-drop works);
                // otherwise the press is Select and runs its mapping. Decided on press, kept until release.
                if down { self.selectIsClick = self.touch.pressIsClick }
                if self.selectIsClick {
                    self.touch.click(down: down)
                    if !down { self.selectIsClick = false }
                    return
                }
            }
            self.gestures.handle(button, down: down)
        }
        remote.start()
        ButtonSuppressor.apply(mappingEnabled)
        touchInput?.attach()

        ptt.onActiveChange = { [weak self] active in
            DispatchQueue.main.async { self?.pttActive = active; self?.updateIcon() }
        }
        stream.onPCM = { [weak self] pcm in self?.ptt.handleVoice(pcm) }
        stream.onStateChange = { [weak self] state in
            DispatchQueue.main.async { self?.micState = state; self?.updateIcon() }
        }
        stream.start()
        batteryMonitor.onLow = { [weak self] battery in
            self?.hud.show(L("遥控器电量低：\(battery.level)%"), seconds: 3)
        }
        batteryMonitor.onChange = { [weak self] _ in self?.updateIcon() }
        batteryMonitor.start()
        DispatchQueue.global().async { Log.info("bluetooth paired devices: \(RemoteConnection.describeAll())") }

        // Sleep / wake: let go of everything before sleeping; after waking, re-establish the mic stream,
        // button suppression and touch surface (the remote and bluetoothd may have reconnected meanwhile).
        let workspace = NSWorkspace.shared.notificationCenter
        workspace.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
            guard let self else { return }
            Log.info("system will sleep")
            self.gestures.reset()
            self.core.async { self.ptt.forceRelease() }
        }
        workspace.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            guard let self else { return }
            Log.info("system did wake")
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                ButtonSuppressor.apply(self.mappingEnabled)
                self.touchInput?.attach()
                self.batteryMonitor.refresh()
                self.stream.restart()
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 12) {
                Log.info("after wake: remote=\(self.remote.isConnected) mic=\(self.micStateText) touch=\(self.touchInput?.isAttached == true)")
            }
        }
        if CommandLine.arguments.contains("--settings") { settings.show() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.checkLocation() }
    }

    /// A downloaded copy must run from /Applications: the Bluetooth authorization (authd) cannot read apps
    /// inside the DMG, ~/Downloads, ~/Documents or ~/Desktop.
    private func checkLocation() {
        let path = Bundle.main.bundlePath
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let bad = path.hasPrefix("/Volumes/") || path.contains("/AppTranslocation/")
            || ["Downloads", "Documents", "Desktop"].contains { path.hasPrefix("\(home)/\($0)/") }
        guard bad else { offerSetupIfNeeded(); return }
        let alert = NSAlert()
        alert.messageText = L("请把 RemoteVoice 移到「应用程序」文件夹")
        alert.informativeText = L("从磁盘映像、下载、文稿或桌面文件夹里运行时，遥控器麦克风无法授权。请把 RemoteVoice 拖到「应用程序」文件夹后再打开。")
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }

    // Re-opening the app (Finder / Spotlight / `open`) shows the settings window.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        settings.show()
        return false
    }

    private func applyAppTouchMode() {
        let id = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        let name = id.flatMap { configStore.config.apps[$0]?.touchMode }
        touch.appModeOverride = name.flatMap { TouchController.Mode(rawValue: $0) }
    }

    func applicationWillTerminate(_ notification: Notification) {
        if CommandLine.arguments.contains("--docs") { return }   // docs preview touched nothing
        touchInput?.detach()
        gestures.reset()
        ButtonSuppressor.apply(false) // give the remote's buttons back to macOS
        core.sync { ptt.forceRelease() }
        stream.stop()
        Log.info("RemoteVoice quit")
    }

    // MARK: - Icon

    private func updateIcon() {
        guard let button = statusItem?.button else { return }
        let symbol: String
        if pttActive { symbol = "mic.fill" }
        else if !remote.isConnected { symbol = "appletvremote.gen4" }
        else if micState == .ready { symbol = "appletvremote.gen4.fill" }
        else { symbol = "exclamationmark.triangle" }
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: "RemoteVoice")
            ?? NSImage(systemSymbolName: "av.remote", accessibilityDescription: "RemoteVoice")
        image?.isTemplate = true
        button.image = image
        button.contentTintColor = pttActive ? .systemRed : nil
        button.toolTip = "RemoteVoice — \(micStateText)"
    }

    // MARK: - Menu

    private var micStateText: String {
        switch micState {
        case .idle: return L("未启动")
        case .connecting: return L("连接中…")
        case .authorizing: return L("等待授权（请在弹窗中输入密码）")
        case .waitingForData: return L("已授权，等待数据（约 10 秒）")
        case .ready: return L("就绪 ✅")
        case .failed(let reason): return reason
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        batteryMonitor.refresh()
        menu.removeAllItems()
        func info(_ title: String) {
            let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            item.isEnabled = false
            menu.addItem(item)
        }
        func action(_ title: String, _ selector: Selector, state: Bool? = nil) {
            let item = NSMenuItem(title: title, action: selector, keyEquivalent: "")
            item.target = self
            if let state { item.state = state ? .on : .off }
            menu.addItem(item)
        }

        info(L("遥控器：\(remote.isConnected ? L("已连接 ✅") : L("未连接"))"))
        if remote.isConnected, let battery = batteryMonitor.battery {
            info(L("遥控器电量：\(battery.text)") + (battery.isLow ? " ⚠️" : ""))
        }
        info(L("遥控器麦克风：\(micStateText)"))
        info(L("蓝牙调试描述文件：\(BluetoothProfileStatus.summary())"))
        info(L("虚拟麦克风：\(mic.isRunning ? "\(L(.init(stringLiteral: Self.virtualMic.1))) ✅" : (mic.lastError ?? L("未启动")))"))
        if pttActive { info(L("🎙 正在收音…")) }
        menu.addItem(.separator())

        let front = NSWorkspace.shared.frontmostApplication
        let profileName = front?.bundleIdentifier.flatMap { id in
            configStore.config.apps[id].map { $0.name ?? id }
        }
        info(L("按键方案：\(mappingEnabled ? (profileName ?? L("默认")) : L("已暂停（遥控器按系统默认工作）"))"))
        if let lastGesture { info(L("最近按键：\(lastGesture)")) }
        let remotesItem = NSMenuItem(title: L("遥控器（蓝牙）"), action: nil, keyEquivalent: "")
        let remotesMenu = NSMenu()
        let paired = RemoteConnection.remotes()
        if paired.isEmpty {
            let none = NSMenuItem(title: L("没有找到已配对的遥控器（需要蓝牙权限）"), action: nil, keyEquivalent: "")
            none.isEnabled = false
            remotesMenu.addItem(none)
        }
        for remote in paired {
            let item = NSMenuItem(title: SettingsDeviceMenu.title(for: remote), action: #selector(toggleRemoteConnection(_:)),
                                  keyEquivalent: "")
            item.target = self
            item.representedObject = remote.id
            item.state = remote.connected ? .on : .off
            remotesMenu.addItem(item)
        }
        remotesItem.submenu = remotesMenu
        menu.addItem(remotesItem)
        let touchItem = NSMenuItem(title: L("触控板：\(touchInput?.isAttached == true ? touch.effectiveMode.title : L("未连接"))"),
                                   action: nil, keyEquivalent: "")
        let touchMenu = NSMenu()
        for mode in TouchController.Mode.allCases {
            let item = NSMenuItem(title: mode.title, action: #selector(selectTouchMode(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = mode.rawValue
            item.state = touch.effectiveMode == mode ? .on : .off
            touchMenu.addItem(item)
        }
        touchItem.submenu = touchMenu
        menu.addItem(touchItem)
        if let error = configStore.lastError { info("⚠️ \(error)") }
        action(L("暂停按键映射"), #selector(toggleMapping), state: !mappingEnabled)
        let settingsItem = NSMenuItem(title: L("设置…"), action: #selector(openSettings), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)
        action(L("导出遥控器设置…"), #selector(exportSettings))
        action(L("导入遥控器设置…"), #selector(importSettings))
        action(L("编辑配置文件（JSON）…"), #selector(openConfig))
        action(L("重新载入配置"), #selector(reloadConfig))
        menu.addItem(.separator())

        action(L("辅助功能权限：\(Permissions.accessibility ? L("已授权 ✅") : L("未授权 — 点此打开设置"))"),
               #selector(openAccessibility))
        action(L("输入监控权限：\(Permissions.inputMonitoring ? L("已授权 ✅") : L("未授权 — 点此打开设置"))"),
               #selector(openInputMonitoring))
        menu.addItem(.separator())

        action(L("重新连接遥控器麦克风"), #selector(reconnectMic))
        if ComponentSetup.available { action(L("安装 / 修复组件（驱动 + 授权）…"), #selector(installComponentsFromMenu)) }
        action(L("安装蓝牙调试描述文件…"), #selector(openProfilePage))
        action(L("开机自动启动"), #selector(toggleLoginItem), state: LoginItem.isEnabled)
        action(L("在 Dock 中显示"), #selector(toggleDock), state: DockPresence.isEnabled)
        action(L("打开日志"), #selector(openLog))
        let languageItem = NSMenuItem(title: "语言 / Language", action: nil, keyEquivalent: "")
        let languageMenu = NSMenu()
        for lang in AppLanguage.allCases {
            let item = NSMenuItem(title: lang.menuTitle, action: #selector(selectLanguage(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = lang.rawValue
            item.state = AppLanguage.current == lang ? .on : .off
            languageMenu.addItem(item)
        }
        languageItem.submenu = languageMenu
        menu.addItem(languageItem)
        menu.addItem(.separator())
        let quit = NSMenuItem(title: L("退出 RemoteVoice"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(quit)
    }

    @objc private func openAccessibility() { Permissions.openAccessibilitySettings() }
    @objc private func openInputMonitoring() { Permissions.openInputMonitoringSettings() }
    @objc private func reconnectMic() { stream.restart() }
    @objc private func openProfilePage() { BluetoothProfileStatus.installOwnProfile() }
    @objc private func installComponentsFromMenu() { installComponents() }

    /// Driver + authorization rule (one admin prompt), then the Bluetooth profile; relaunches so the
    /// virtual microphone and the new rule take effect.
    func installComponents() {
        NSApp.activate(ignoringOtherApps: true)
        if let error = ComponentSetup.install() {
            let alert = NSAlert()
            alert.messageText = L("组件安装失败")
            alert.informativeText = error
            alert.runModal()
            return
        }
        let alert = NSAlert()
        alert.messageText = L("驱动和授权已安装")
        alert.informativeText = BluetoothProfileStatus.isInstalled
            ? L("RemoteVoice 将重新启动。")
            : L("接下来会打开蓝牙调试描述文件：在「系统设置 → 通用 → 设备管理」里双击它并点「安装」。RemoteVoice 将重新启动。")
        alert.runModal()
        if !BluetoothProfileStatus.isInstalled { BluetoothProfileStatus.installOwnProfile() }
        relaunch()
    }

    private func relaunch() {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/sh")
        task.arguments = ["-c", "sleep 1; /usr/bin/open \"$0\" --args --settings", Bundle.main.bundlePath]
        try? task.run()
        NSApp.terminate(nil)
    }

    /// First launch of a downloaded copy: offer the one-step setup when the driver is missing.
    private func offerSetupIfNeeded() {
        guard ComponentSetup.available, !ComponentSetup.driverInstalled,
              !UserDefaults.standard.bool(forKey: "setupOfferDeclined") else { return }
        let alert = NSAlert()
        alert.messageText = L("欢迎使用 RemoteVoice")
        alert.informativeText = L("要用遥控器麦克风说话，需要安装 RemoteVoice Mic 虚拟麦克风驱动并设置蓝牙授权（需要输入一次管理员密码），然后安装蓝牙调试描述文件。现在安装吗？")
        alert.addButton(withTitle: L("安装"))
        alert.addButton(withTitle: L("以后再说"))
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn { installComponents() }
        else { UserDefaults.standard.set(true, forKey: "setupOfferDeclined") }
    }
    @objc private func toggleLoginItem() { LoginItem.setEnabled(!LoginItem.isEnabled) }
    @objc private func toggleDock() { DockPresence.isEnabled.toggle() }
    @objc private func openLog() { NSWorkspace.shared.open(Log.fileURL) }
    @objc private func openConfig() { NSWorkspace.shared.open(configStore.url) }
    @objc private func reloadConfig() { configStore.load() }
    @objc private func openSettings() { settings.show() }

    @objc private func toggleRemoteConnection(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String,
              let remote = RemoteConnection.remotes().first(where: { $0.id == id }) else { return }
        if remote.connected && remote.isSiriRemote { gestures.reset(); core.async { self.ptt.forceRelease() } }
        hud.show((remote.connected ? L("断开") : L("连接")) + " " + remote.name + "…")
        RemoteConnection.setConnected(!remote.connected, address: id) { [weak self] ok in
            if !ok {
                self?.hud.show(remote.connected ? L("断开「\(remote.name)」失败")
                                                : L("连接「\(remote.name)」失败：按一下遥控器上的任意键唤醒它再试"), seconds: 3)
            }
            self?.settings.model.refreshRemotes()
        }
    }

    @objc private func exportSettings() {
        settings.model.flushPendingSave()
        SettingsTransfer.export(config: configStore.config)
    }

    @objc private func importSettings() {
        guard let bundle = SettingsTransfer.pickAndConfirmImport() else { return }
        settings.model.cancelPendingSave()
        SettingsTransfer.backupCurrentConfig(store: configStore)
        configStore.save(bundle.config)
        configStore.load()   // applies (and migrates older versions) right away
        let prefs = bundle.preferences
        if let raw = prefs.language, let lang = AppLanguage(rawValue: raw) { AppLanguage.current = lang }
        if let dock = prefs.showInDock { DockPresence.isEnabled = dock }
        if let paused = prefs.mappingPaused, paused == mappingEnabled { toggleMapping() }
        settings.model.reloadFromDisk()
        updateIcon()
        Log.info("settings imported: \(bundle.summary)")
        SettingsTransfer.alert(L("已导入"), bundle.summary)
    }
    @objc private func selectLanguage(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let lang = AppLanguage(rawValue: raw) else { return }
        AppLanguage.current = lang
        updateIcon()
    }

    private func statusLines() -> [(String, String)] {
        [
            (L("遥控器"), remote.isConnected ? L("已连接 ✅") : L("未连接")),
            (L("遥控器电量"), batteryMonitor.battery.map { $0.text + ($0.isLow ? " ⚠️" : "") } ?? "—"),
            (L("遥控器麦克风"), micStateText),
            (L("蓝牙调试描述文件"), BluetoothProfileStatus.summary()),
            (L("RemoteVoice Mic 驱动"), ComponentSetup.driverInstalled ? L("已安装 ✅") : L("未安装")),
            (L("虚拟麦克风"), mic.isRunning ? "\(L(.init(stringLiteral: Self.virtualMic.1))) ✅" : (mic.lastError ?? L("未启动"))),
            (L("触控板"), touchInput?.isAttached == true ? L("已连接 · \(touch.effectiveMode.title)") : L("未连接")),
            (L("按键映射"), mappingEnabled ? L("开启") : L("已暂停")),
            (L("辅助功能权限"), Permissions.accessibility ? L("已授权 ✅") : L("未授权")),
            (L("输入监控权限"), Permissions.inputMonitoring ? L("已授权 ✅") : L("未授权")),
            (L("配置"), configStore.lastError ?? L("正常")),
        ]
    }
    @objc private func selectTouchMode(_ sender: NSMenuItem) {
        guard let name = sender.representedObject as? String else { return }
        hud.show(L("触控板：\(touch.setMode(name).title)"))
    }
    @objc private func toggleMapping() {
        mappingEnabled.toggle()
        gestures.reset()
        core.async { [ptt] in ptt.forceRelease() }
        ButtonSuppressor.apply(mappingEnabled)
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
DockPresence.apply()
app.run()
