import CoreBluetooth
import Foundation
import IOKit.hid
import os

private let log = Logger(subsystem: "io.github.ivansandev.riptide", category: "bluetooth")

/// The R1 in Bluetooth mode. Over Bluetooth the mouse offers no configuration
/// channel (no HID feature reports, and its only vendor GATT service is an SDK
/// demo), so all Riptide can do is notice it and read the standard battery level.
///
/// Presence comes from IOKit and needs no permission. Core Bluetooth, which
/// macOS gates behind a Bluetooth prompt, starts only once an R1 is connected
/// over Bluetooth, so people who use the receiver are never asked.
@MainActor
final class BluetoothMouse: NSObject, ObservableObject {
    @Published private(set) var isConnected = false
    @Published private(set) var battery: Int?
    /// The user declined Bluetooth access, so the battery level cannot be read.
    @Published private(set) var accessDenied = false

    private var manager: IOHIDManager?
    private var devices: Set<String> = []
    private var central: CBCentralManager?
    private var peripheral: CBPeripheral?
    private var retry: Timer?

    func start() {
        let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        IOHIDManagerSetDeviceMatching(manager, [
            kIOHIDVendorIDKey: BluetoothR1.vendorID,
            kIOHIDProductIDKey: BluetoothR1.productID,
            kIOHIDTransportKey: BluetoothR1.transport,
        ] as CFDictionary)
        let context = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerRegisterDeviceMatchingCallback(manager, { context, _, _, device in
            let this = Unmanaged<BluetoothMouse>.fromOpaque(context!).takeUnretainedValue()
            let name = IOHIDDeviceGetProperty(device, kIOHIDProductKey as CFString) as? String
            let id = IOHIDDeviceGetProperty(device, kIOHIDLocationIDKey as CFString) as? Int ?? 0
            MainActor.assumeIsolated { this.matched(name: name, id: "\(id)", present: true) }
        }, context)
        IOHIDManagerRegisterDeviceRemovalCallback(manager, { context, _, _, device in
            let this = Unmanaged<BluetoothMouse>.fromOpaque(context!).takeUnretainedValue()
            let name = IOHIDDeviceGetProperty(device, kIOHIDProductKey as CFString) as? String
            let id = IOHIDDeviceGetProperty(device, kIOHIDLocationIDKey as CFString) as? Int ?? 0
            MainActor.assumeIsolated { this.matched(name: name, id: "\(id)", present: false) }
        }, context)
        IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
        // Opening is not needed to be told about arrivals and removals, and
        // would ask for Input Monitoring because the device is a mouse.
        self.manager = manager
    }

    private func matched(name: String?, id: String, present: Bool) {
        guard BluetoothR1.isR1(name: name) else { return }
        log.info("R1 over Bluetooth \(present ? "appeared" : "left", privacy: .public)")
        if present { devices.insert(id) } else { devices.remove(id) }
        let connected = !devices.isEmpty
        guard connected != isConnected else { return }
        isConnected = connected
        if connected {
            startBattery()
        } else {
            stopBattery()
        }
    }

    // MARK: Battery over Core Bluetooth

    private func startBattery() {
        if central == nil {
            central = CBCentralManager(delegate: self, queue: .main)
        } else {
            connectToMouse()
        }
        // The Bluetooth stack can lag a moment behind IOKit; look again shortly.
        retry?.invalidate()
        retry = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.isConnected, self.battery == nil else { self?.retry?.invalidate(); return }
                self.connectToMouse()
            }
        }
    }

    private func stopBattery() {
        retry?.invalidate()
        if let peripheral { central?.cancelPeripheralConnection(peripheral) }
        peripheral = nil
        battery = nil
    }

    private func connectToMouse() {
        guard let central, central.state == .poweredOn, peripheral == nil else { return }
        let connected = central.retrieveConnectedPeripherals(withServices: [BluetoothR1.batteryService])
        log.info("connected battery peripherals: \(connected.map { $0.name ?? "?" }.joined(separator: ", "), privacy: .public)")
        guard let mouse = connected.first(where: { BluetoothR1.isR1(name: $0.name) }) else { return }
        peripheral = mouse
        mouse.delegate = self
        // Joins the link macOS already has open for the mouse; nothing is re-paired.
        central.connect(mouse)
    }

    fileprivate func received(_ data: Data?) {
        guard let level = BluetoothR1.batteryLevel(data) else { return }
        battery = level
    }
}

extension BluetoothMouse: CBCentralManagerDelegate, CBPeripheralDelegate {
    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        log.info("central state \(central.state.rawValue, privacy: .public) authorization \(CBManager.authorization.rawValue, privacy: .public)")
        MainActor.assumeIsolated {
            accessDenied = CBManager.authorization == .denied || CBManager.authorization == .restricted
            if central.state == .poweredOn { connectToMouse() } else { peripheral = nil }
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        log.info("attached to \(peripheral.name ?? "?", privacy: .public)")
        peripheral.discoverServices([BluetoothR1.batteryService])
    }

    nonisolated func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        log.error("attach failed: \(error?.localizedDescription ?? "unknown", privacy: .public)")
        MainActor.assumeIsolated { self.peripheral = nil }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        MainActor.assumeIsolated {
            self.peripheral = nil
            battery = nil
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        for service in peripheral.services ?? [] where service.uuid == BluetoothR1.batteryService {
            peripheral.discoverCharacteristics([BluetoothR1.batteryLevel], for: service)
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        for characteristic in service.characteristics ?? [] where characteristic.uuid == BluetoothR1.batteryLevel {
            peripheral.readValue(for: characteristic)
            if characteristic.properties.contains(.notify) { peripheral.setNotifyValue(true, for: characteristic) }
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard characteristic.uuid == BluetoothR1.batteryLevel, error == nil else { return }
        log.info("battery level \(characteristic.value?.first ?? 255, privacy: .public)")
        let value = characteristic.value
        MainActor.assumeIsolated { received(value) }
    }
}

/// How the R1 looks in Bluetooth mode. Its firmware borrows Microsoft's vendor
/// ID with product 0x0040, so the advertised name is checked as well to avoid
/// claiming a real Microsoft mouse.
enum BluetoothR1 {
    static let vendorID = 0x045E
    static let productID = 0x0040
    static let transport = "Bluetooth Low Energy"
    static let batteryService = CBUUID(string: "180F")
    static let batteryLevel = CBUUID(string: "2A19")

    static func isR1(name: String?) -> Bool {
        guard let name = name?.lowercased() else { return false }
        return name.hasPrefix("r1mouse") || name.contains("attack shark")
    }

    /// The Battery Level characteristic is one byte, 0–100.
    static func batteryLevel(_ data: Data?) -> Int? {
        guard let byte = data?.first, byte <= 100 else { return nil }
        return Int(byte)
    }
}
