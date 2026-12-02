import Foundation
import IOKit.ps

/// Siri Remote battery, read from macOS's accessory power sources (the same data `pmset -g accps` shows).
/// The remote reports level and charging state over Bluetooth; nothing is sent to the remote.
struct RemoteBattery: Equatable {
    var level: Int              // 0…100
    var charging: Bool
    var externalPower: Bool     // USB-C plugged in
    var lowWarnLevel: Int

    var isLow: Bool { !externalPower && level <= max(lowWarnLevel, 15) }

    var symbol: String {
        if charging || externalPower { return "battery.100percent.bolt" }
        switch level {
        case 76...: return "battery.100percent"
        case 51...: return "battery.75percent"
        case 26...: return "battery.50percent"
        case 11...: return "battery.25percent"
        default: return "battery.0percent"
        }
    }

    var text: String {
        charging ? L("\(level)% · 充电中") : (externalPower ? L("\(level)% · 已接电源") : "\(level)%")
    }

    /// `IOPSCopyPowerSourcesByType` (type 4 = accessories) is what pmset uses; the public
    /// `IOPSCopyPowerSourcesInfo` is the fallback and also lists accessories on current macOS.
    private typealias ByType = @convention(c) (Int32) -> Unmanaged<CFTypeRef>?
    private static let byType: ByType? = {
        guard let handle = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_NOW),
              let symbol = dlsym(handle, "IOPSCopyPowerSourcesByType") else { return nil }
        return unsafeBitCast(symbol, to: ByType.self)
    }()

    static func read() -> RemoteBattery? {
        let info = byType?(4)?.takeRetainedValue() ?? IOPSCopyPowerSourcesInfo().takeRetainedValue()
        let list = IOPSCopyPowerSourcesList(info).takeRetainedValue() as [CFTypeRef]
        for source in list {
            guard let d = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  d["Vendor ID"] as? Int == RemoteHID.vendorID, d["Product ID"] as? Int == RemoteHID.productID,
                  d["Is Present"] as? Bool ?? true,
                  let current = d["Current Capacity"] as? Int else { continue }
            let max = d["Max Capacity"] as? Int ?? 100
            return RemoteBattery(level: max > 0 ? Int((Double(current) / Double(max) * 100).rounded()) : current,
                                 charging: d["Is Charging"] as? Bool ?? false,
                                 externalPower: (d["Power Source State"] as? String) == "AC Power",
                                 lowWarnLevel: d["Low Warn Level"] as? Int ?? 10)
        }
        return nil
    }
}

/// Polls the battery (cheap) and reports changes; warns once per discharge when it gets low.
final class RemoteBatteryMonitor {
    private(set) var battery: RemoteBattery?
    var onChange: ((RemoteBattery?) -> Void)?
    var onLow: ((RemoteBattery) -> Void)?
    private var timer: Timer?
    private var warned = false

    func start() {
        refresh()
        let timer = Timer(timeInterval: 60, repeats: true) { [weak self] _ in self?.refresh() }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func refresh() {
        let new = RemoteBattery.read()
        guard new != battery else { return }
        battery = new
        if let new {
            Log.info("remote battery \(new.level)% charging=\(new.charging) external=\(new.externalPower)")
            if new.isLow, !warned { warned = true; onLow?(new) }
            if !new.isLow { warned = false }
        }
        onChange?(new)
    }
}
