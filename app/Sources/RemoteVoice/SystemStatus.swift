import AppKit
import ApplicationServices
import IOKit.hid
import ServiceManagement

/// Bluetooth HCI tracing needs a configuration profile with a `com.apple.MobileBluetooth.debug` payload.
/// - Our own "RemoteVoice Bluetooth HCI" profile (profile/RemoteVoice-Bluetooth-HCI.mobileconfig): no expiry.
/// - Apple's "Bluetooth Logging for macOS": expires 3 days after install; it also installs a system-logging payload,
///   which is how the two are told apart.
enum BluetoothProfileStatus {
    static let managedPrefs = URL(fileURLWithPath: "/Library/Managed Preferences/com.apple.MobileBluetooth.debug.plist")
    static let appleLoggingPrefs = URL(fileURLWithPath: "/Library/Managed Preferences/com.apple.system.logging.plist")
    static let lifetime: TimeInterval = 3 * 24 * 3600
    static let downloadURL = URL(string: "https://developer.apple.com/bug-reporting/profiles-and-logs/?name=bluetooth")!
    /// Bundled copy of our own profile (copied into the app by build-app.sh).
    static var bundledProfile: URL? { Bundle.main.url(forResource: "RemoteVoice-Bluetooth-HCI", withExtension: "mobileconfig") }

    static var isInstalled: Bool { FileManager.default.fileExists(atPath: managedPrefs.path) }
    static var isAppleProfile: Bool { FileManager.default.fileExists(atPath: appleLoggingPrefs.path) }

    /// nil = not installed or no expiry; otherwise the estimated expiry date of Apple's profile.
    static func expiry() -> Date? {
        guard isInstalled, isAppleProfile,
              let attrs = try? FileManager.default.attributesOfItem(atPath: managedPrefs.path),
              let modified = attrs[.modificationDate] as? Date else { return nil }
        return modified.addingTimeInterval(lifetime)
    }

    /// Opens our profile so System Settings offers to install it.
    static func installOwnProfile() {
        if let url = bundledProfile { NSWorkspace.shared.open(url) } else { NSWorkspace.shared.open(downloadURL) }
    }

    static func summary() -> String {
        guard isInstalled else { return L("未安装（遥控器麦克风不可用）") }
        guard let expiry = expiry() else { return L("RemoteVoice 描述文件 · 长期有效 ✅") }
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
