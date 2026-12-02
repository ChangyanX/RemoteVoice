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

/// One-step setup for a downloaded copy: installs the bundled "RemoteVoice Mic" driver, sets the
/// Bluetooth packet-logger right to "password once per login", restarts Core Audio (one admin prompt),
/// then opens the Bluetooth profile for installation. Files come from the app bundle (release builds).
enum ComponentSetup {
    static let driverDest = "/Library/Audio/Plug-Ins/HAL/RemoteVoiceMic.driver"
    static var bundledDriver: URL? { Bundle.main.url(forResource: "RemoteVoiceMic", withExtension: "driver") }
    static var bundledAuthScript: URL? { Bundle.main.url(forResource: "auth-once-per-login", withExtension: "sh") }
    static var driverInstalled: Bool { FileManager.default.fileExists(atPath: driverDest) }
    static var available: Bool { bundledDriver != nil && bundledAuthScript != nil }

    private static func quoted(_ s: String) -> String { "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }

    /// Runs on the main thread (the admin prompt is modal). Returns an error message, or nil on success.
    static func install() -> String? {
        guard let driver = bundledDriver, let auth = bundledAuthScript else {
            return L("这个版本没有内置安装组件，请按 docs/SETUP.md 手动安装。")
        }
        let dest = quoted(driverDest)
        let command = [
            "rm -rf \(dest)",
            "/usr/bin/ditto \(quoted(driver.path)) \(dest)",
            "/usr/sbin/chown -R root:wheel \(dest)",
            "/usr/bin/xattr -dr com.apple.quarantine \(dest) || true",
            "/bin/zsh \(quoted(auth.path))",
            "/bin/launchctl kickstart -k system/com.apple.audio.coreaudiod || /usr/bin/killall coreaudiod",
        ].joined(separator: " && ")
        let source = "do shell script \"\(command.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\""))\" with administrator privileges"
        var error: NSDictionary?
        NSAppleScript(source: source)?.executeAndReturnError(&error)
        if let error {
            Log.info("component setup failed: \(error[NSAppleScript.errorMessage] ?? error)")
            return (error[NSAppleScript.errorNumber] as? Int) == -128 ? L("已取消") : "\(error[NSAppleScript.errorMessage] ?? error)"
        }
        Log.info("component setup done (driver + auth rule)")
        return nil
    }
}
