import CoreBluetooth
import Foundation

/// Disconnect / reconnect Bluetooth LE remotes (the Siri Remote is BLE HID). IOBluetooth's
/// closeConnection() has no effect on LE links, so this uses CoreBluetooth:
/// - disconnect: attach to the link, then the private `-[CBCentralManager cancelPeripheralConnection:options:]`
///   with Force + DoNotAutoConnectBuiltInServices, which drops it even though macOS's HID stack uses it;
/// - connect: the public `connect(_:options:)`; once the link is up macOS re-attaches the HID service.
/// Peripheral identifiers are remembered by name so a disconnected remote can be reconnected later.
final class BLERemoteControl: NSObject, CBCentralManagerDelegate {
    static let shared = BLERemoteControl()

    private let queue = DispatchQueue(label: "RemoteVoice.ble")
    private lazy var central = CBCentralManager(delegate: self, queue: queue)
    private var peripherals: [String: CBPeripheral] = [:]          // by name
    private var pending: [(CBCentralManager) -> Void] = []
    private var connectCompletions: [UUID: (Bool) -> Void] = [:]
    private static let hid = CBUUID(string: "1812"), battery = CBUUID(string: "180F")
    private static let defaultsKey = "blePeripheralIDs"

    // MARK: public

    /// nil when the named device is not an LE peripheral (then the caller falls back to IOBluetooth).
    /// A cancel only acts on connections this app holds, so the app first attaches to the existing
    /// link (instant, it is already up), then force-cancels it without letting macOS re-attach HID.
    func disconnect(name: String, completion: @escaping (Bool?) -> Void) {
        withCentral { central in
            guard let peripheral = self.findPeripheral(name: name, central: central) else {
                completion(nil); return
            }
            let cancel = {
                self.forceCancel(peripheral, central: central)
                Log.info("ble force-disconnect \(name)")
                self.queue.asyncAfter(deadline: .now() + 1.0) { completion(true) }
            }
            if peripheral.state == .connected { cancel(); return }
            self.connectCompletions[peripheral.identifier] = { _ in cancel() }
            central.connect(peripheral, options: nil)
            self.queue.asyncAfter(deadline: .now() + 3) {   // attach timeout: cancel anyway
                if self.connectCompletions.removeValue(forKey: peripheral.identifier) != nil { cancel() }
            }
        }
    }

    func connect(name: String, completion: @escaping (Bool?) -> Void) {
        withCentral { central in
            guard let peripheral = self.findPeripheral(name: name, central: central) else {
                completion(nil); return
            }
            if peripheral.state == .connected { completion(true); return }
            self.connectCompletions[peripheral.identifier] = completion
            central.connect(peripheral, options: nil)
            Log.info("ble connect \(name)")
            self.queue.asyncAfter(deadline: .now() + 12) {
                if let done = self.connectCompletions.removeValue(forKey: peripheral.identifier) {
                    central.cancelPeripheralConnection(peripheral)
                    done(false)
                }
            }
        }
    }

    // MARK: lookup

    private func findPeripheral(name: String, central: CBCentralManager) -> CBPeripheral? {
        if let p = peripherals[name] { return p }
        for p in central.retrieveConnectedPeripherals(withServices: [Self.hid, Self.battery]) {
            if let n = p.name { remember(p, name: n) }
        }
        if let p = peripherals[name] { return p }
        if let ids = UserDefaults.standard.dictionary(forKey: Self.defaultsKey) as? [String: String],
           let raw = ids[name], let uuid = UUID(uuidString: raw),
           let p = central.retrievePeripherals(withIdentifiers: [uuid]).first {
            peripherals[name] = p
            return p
        }
        return nil
    }

    private func remember(_ peripheral: CBPeripheral, name: String) {
        peripherals[name] = peripheral
        var ids = UserDefaults.standard.dictionary(forKey: Self.defaultsKey) as? [String: String] ?? [:]
        ids[name] = peripheral.identifier.uuidString
        UserDefaults.standard.set(ids, forKey: Self.defaultsKey)
    }

    private func forceCancel(_ peripheral: CBPeripheral, central: CBCentralManager) {
        let selector = NSSelectorFromString("cancelPeripheralConnection:options:")
        if let options = Self.cancelOptions, let method = class_getInstanceMethod(type(of: central), selector) {
            typealias Fn = @convention(c) (AnyObject, Selector, CBPeripheral, NSDictionary) -> Void
            unsafeBitCast(method_getImplementation(method), to: Fn.self)(central, selector, peripheral, options)
        } else {
            central.cancelPeripheralConnection(peripheral)
        }
    }

    /// Force + DoNotAutoConnectBuiltInServices (private keys, read from CoreBluetooth's exports):
    /// without the second one macOS re-attaches the HID service and the link comes straight back.
    private static let cancelOptions: NSDictionary? = {
        guard let handle = dlopen("/System/Library/Frameworks/CoreBluetooth.framework/CoreBluetooth", RTLD_NOW) else { return nil }
        func key(_ name: String) -> String? {
            guard let sym = dlsym(handle, name) else { return nil }
            return sym.assumingMemoryBound(to: NSString.self).pointee as String
        }
        guard let force = key("CBCancelPeripheralConnectionOptionForce"),
              let noAuto = key("CBCancelPeripheralConnectionOptionDoNotAutoConnectBuiltInServices") else { return nil }
        return [force: true, noAuto: true]
    }()

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        Log.info("ble didDisconnect \(peripheral.name ?? "?") \(error?.localizedDescription ?? "")")
    }

    // MARK: central lifecycle

    private func withCentral(_ work: @escaping (CBCentralManager) -> Void) {
        queue.async {
            let central = self.central
            if central.state == .poweredOn { work(central) } else { self.pending.append(work) }
        }
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        guard central.state == .poweredOn else { return }
        let work = pending
        pending.removeAll()
        work.forEach { $0(central) }
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        connectCompletions.removeValue(forKey: peripheral.identifier)?(true)
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        Log.info("ble connect failed: \(error?.localizedDescription ?? "?")")
        connectCompletions.removeValue(forKey: peripheral.identifier)?(false)
    }
}
