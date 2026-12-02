import Foundation
import IOBluetooth

/// Paired remotes (Siri Remotes and other Bluetooth remotes) and their connection state, with
/// connect / disconnect through IOBluetooth. Needs the Bluetooth privacy permission.
/// Only the Siri Remote (3rd gen) is fully supported by the mapping engine; other remotes can still be
/// connected or disconnected from here.
struct PairedRemote: Identifiable, Equatable {
    let id: String          // Bluetooth address
    let name: String
    let connected: Bool
    let isSiriRemote: Bool
}

enum RemoteConnection {
    private static func isRemote(_ device: IOBluetoothDevice) -> Bool {
        let name = (device.name ?? "").lowercased()
        return name.contains("remote") || name.contains("遥控") || name.contains("siri")
    }

    private static func pairedDevices() -> [IOBluetoothDevice] {
        (IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice]) ?? []
    }

    /// Paired remotes, Siri Remotes first.
    static func remotes() -> [PairedRemote] {
        pairedDevices().filter(isRemote).map {
            PairedRemote(id: $0.addressString ?? UUID().uuidString, name: $0.name ?? "?",
                         connected: $0.isConnected(), isSiriRemote: ($0.name ?? "").contains("Siri Remote"))
        }
        .sorted { ($0.isSiriRemote ? 0 : 1, $0.name) < ($1.isSiriRemote ? 0 : 1, $1.name) }
    }

    /// Everything IOBluetooth reports (for the log, to diagnose what is visible).
    static func describeAll() -> String {
        pairedDevices().map { "\($0.name ?? "?") [\($0.isConnected() ? "connected" : "—")]" }.joined(separator: ", ")
    }

    private static func device(_ address: String) -> IOBluetoothDevice? {
        IOBluetoothDevice(addressString: address)
    }

    /// LE remotes (Siri Remote) go through CoreBluetooth; classic ones through IOBluetooth.
    /// Completion on main with the final connected state matching the request.
    static func setConnected(_ connect: Bool, address: String, completion: @escaping (Bool) -> Void) {
        let name = device(address)?.name ?? address
        let finish: (Bool) -> Void = { ok in DispatchQueue.main.async { completion(ok) } }
        let ble = BLERemoteControl.shared
        let handleLE: (Bool?) -> Void = { result in
            if result != nil {
                // trust the system's view of the link, not CoreBluetooth's per-app peripheral state
                DispatchQueue.global().asyncAfter(deadline: .now() + 1) {
                    let connected = device(address)?.isConnected() ?? !connect
                    Log.info("bluetooth(le) \(connect ? "connect" : "disconnect") \(name): connected=\(connected)")
                    finish(connected == connect)
                }
            } else {
                classic(connect, address: address, completion: finish)   // not an LE peripheral
            }
        }
        if connect { ble.connect(name: name, completion: handleLE) } else { ble.disconnect(name: name, completion: handleLE) }
    }

    private static func classic(_ connect: Bool, address: String, completion: @escaping (Bool) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            guard let device = device(address) else { completion(false); return }
            let result = connect ? device.openConnection() : device.closeConnection()
            Thread.sleep(forTimeInterval: connect ? 2.0 : 1.0)
            Log.info("bluetooth(classic) \(connect ? "connect" : "disconnect") \(device.name ?? address): result=\(result) connected=\(device.isConnected())")
            completion(result == kIOReturnSuccess && device.isConnected() == connect)
        }
    }
}
