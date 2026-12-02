import AppKit
import UniformTypeIdentifiers

/// Export / import every Siri Remote setting: button mapping (default + per-app profiles), macros, touchpad,
/// gesture timing, plus app preferences (language, Dock, mapping paused). One JSON file, `.remotevoice`.
struct SettingsBundle: Codable {
    static let formatName = "RemoteVoice settings"
    static let currentFormatVersion = 1

    var format = SettingsBundle.formatName
    var formatVersion = SettingsBundle.currentFormatVersion
    var exportedAt = Date()
    var appVersion: String?
    var remote = "Apple Siri Remote (3rd gen, A2854)"
    var preferences: Preferences
    var config: RemoteConfig

    struct Preferences: Codable {
        var language: String?
        var showInDock: Bool?
        var mappingPaused: Bool?
    }

    static func current(config: RemoteConfig) -> SettingsBundle {
        let defaults = UserDefaults.standard
        return SettingsBundle(
            appVersion: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
            preferences: Preferences(language: AppLanguage.current.rawValue,
                                     showInDock: DockPresence.isEnabled,
                                     mappingPaused: defaults.bool(forKey: "mappingPaused")),
            config: config)
    }

    /// Accepts an exported bundle, or a bare config.json.
    static func decode(_ data: Data) throws -> SettingsBundle {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let bundle = try? decoder.decode(SettingsBundle.self, from: data), bundle.format == formatName {
            guard bundle.formatVersion <= currentFormatVersion else {
                throw TransferError.newerFormat(bundle.formatVersion)
            }
            return bundle
        }
        let config = try decoder.decode(RemoteConfig.self, from: data)
        return SettingsBundle(preferences: Preferences(), config: config)
    }

    func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(self)
    }

    var summary: String {
        L("\(config.buttons.count) 个按键 · \(config.apps.count) 个 App 方案 · \(config.macros.count) 个组合动作")
    }
}

enum TransferError: LocalizedError {
    case newerFormat(Int)
    var errorDescription: String? {
        switch self {
        case .newerFormat(let v): return L("这个文件来自更新版本的 RemoteVoice（格式 \(v)），请先升级 App")
        }
    }
}

enum SettingsTransfer {
    static let fileType = UTType(filenameExtension: "remotevoice", conformingTo: .json) ?? .json

    static func export(config: RemoteConfig) {
        let panel = NSSavePanel()
        panel.title = L("导出遥控器设置")
        panel.allowedContentTypes = [fileType]
        let stamp = DateFormatter.localizedString(from: Date(), dateStyle: .short, timeStyle: .none)
            .replacingOccurrences(of: "/", with: "-")
        panel.nameFieldStringValue = "RemoteVoice \(stamp).remotevoice"
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try SettingsBundle.current(config: config).encoded().write(to: url, options: .atomic)
            Log.info("settings exported → \(url.lastPathComponent)")
            alert(L("已导出"), L("设置已保存到「\(url.lastPathComponent)」。"))
        } catch {
            alert(L("导出失败"), error.localizedDescription)
        }
    }

    /// Returns the imported bundle after the user confirmed; the caller applies it.
    static func pickAndConfirmImport() -> SettingsBundle? {
        let panel = NSOpenPanel()
        panel.title = L("导入遥控器设置")
        panel.allowedContentTypes = [fileType, .json]
        panel.allowsMultipleSelection = false
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        let bundle: SettingsBundle
        do {
            bundle = try SettingsBundle.decode(Data(contentsOf: url))
        } catch {
            alert(L("无法导入"), L("文件不是有效的 RemoteVoice 设置：\(error.localizedDescription)"))
            return nil
        }
        let confirm = NSAlert()
        confirm.messageText = L("用这个文件替换当前所有遥控器设置？")
        confirm.informativeText = L("文件内容：\(bundle.summary)。当前设置会先自动备份到设置文件夹。")
        confirm.addButton(withTitle: L("替换"))
        confirm.addButton(withTitle: L("取消"))
        return confirm.runModal() == .alertFirstButtonReturn ? bundle : nil
    }

    /// Keep a copy of the current config before an import overwrites it.
    static func backupCurrentConfig(store: ConfigStore) {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let backup = store.directory.appendingPathComponent("config.backup-import-\(formatter.string(from: Date())).json")
        try? FileManager.default.copyItem(at: store.url, to: backup)
        Log.info("config backed up → \(backup.lastPathComponent)")
    }

    static func alert(_ title: String, _ text: String) {
        let a = NSAlert()
        a.messageText = title
        a.informativeText = text
        a.runModal()
    }
}
