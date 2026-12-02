import AppKit
import ApplicationServices
import IOKit.hid
import ServiceManagement

/// Apple's "Bluetooth Logging for macOS" profile: installed → managed prefs file exists; expires 3 days after install.
enum BluetoothProfileStatus {
    static let managedPrefs = URL(fileURLWithPath: "/Library/Managed Preferences/com.apple.MobileBluetooth.debug.plist")
    static let lifetime: TimeInterval = 3 * 24 * 3600
    static let downloadURL = URL(string: "https://developer.apple.com/bug-reporting/profiles-and-logs/?name=bluetooth")!

    /// nil = not installed; otherwise the estimated expiry date.
    static func expiry() -> Date? {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: managedPrefs.path),
              let modified = attrs[.modificationDate] as? Date else { return nil }
        return modified.addingTimeInterval(lifetime)
    }

    static func summary() -> String {
        guard let expiry = expiry() else { return L("未安装（遥控器麦克风不可用）") }
        let remaining = expiry.timeIntervalSinceNow
        if remaining <= 0 { return L("可能已过期，请重新安装") }
        let hours = Int(remaining / 3600)
        return hours >= 24 ? L("约 \(hours / 24) 天 \(hours % 24) 小时后过期") : L("约 \(hours) 小时后过期 ⚠️")
    }
}

enum Permissions {
    static var accessibility: Bool { CGPreflightPostEventAccess() }
    static var inputMonitoring: Bool { IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) == kIOHIDAccessTypeGranted }

    static func requestAll() {
        if !accessibility { _ = CGRequestPostEventAccess() }
        if !inputMonitoring { _ = IOHIDRequestAccess(kIOHIDRequestTypeListenEvent) }
    }

    static func openAccessibilitySettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }

    static func openInputMonitoringSettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent")!)
    }
}

enum LoginItem {
    static var isEnabled: Bool { SMAppService.mainApp.status == .enabled }

    static func setEnabled(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            Log.info("login item → \(enabled)")
        } catch {
            Log.info("login item change failed: \(error)")
        }
    }
}
