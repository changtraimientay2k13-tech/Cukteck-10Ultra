import Foundation
import Combine
import CoreBluetooth

struct BLECharacteristicInfo: Identifiable {
    let id: String
    let service: String
    let properties: String
}

@MainActor
final class BLEManager: NSObject, ObservableObject {
    @Published var status = "Đang kiểm tra Bluetooth"
    @Published var isScanning = false
    @Published var devices: [NearbyDevice] = []
    @Published var connectedName: String?
    @Published var discovered: [BLECharacteristicInfo] = []
    @Published var latestPacket = "Chưa nhận dữ liệu"
    @Published var packetCount = 0
    @Published var isCuktechDevice = false
    @Published var firmwareVersion = "Chưa đọc"
    @Published var hasMiotService = false
    @Published private(set) var hasSavedDevice = UserDefaults.standard.string(forKey: Self.savedPeripheralKey) != nil

    private static let savedPeripheralKey = "cuktech.savedPeripheralUUID"
    private var central: CBCentralManager!
    private var connectedPeripheral: CBPeripheral?
    private var reconnectTask: Task<Void, Never>?
    private var isConnecting = false
    private var userRequestedDisconnect = false
    private var isAutomaticReconnect = false

    override init() {
        super.init()
        central = CBCentralManager(delegate: self, queue: .main)
    }

    // Called automatically when CoreBluetooth becomes ready, including after app relaunch.
    private func reconnectSavedDeviceIfPossible() {
        guard !userRequestedDisconnect,
              let rawID = UserDefaults.standard.string(forKey: Self.savedPeripheralKey),
              let id = UUID(uuidString: rawID),
              central.state == .poweredOn,
              connectedPeripheral == nil,
              !isConnecting else { return }

        isAutomaticReconnect = true
        status = "Đang tự kết nối CUKTECH đã lưu…"
        let matches = central.retrievePeripherals(withIdentifiers: [id])
        if let peripheral = matches.first {
            beginConnection(to: peripheral)
        } else {
            // Some peripherals are not returned until they advertise again.
            devices.removeAll()
            isScanning = true
            central.scanForPeripherals(withServices: nil)
            status = "Đang tìm lại CUKTECH đã ghép nối…"
        }
    }

    private func beginConnection(to peripheral: CBPeripheral) {
        central.stopScan()
        isScanning = false
        isConnecting = true
        connectedPeripheral = peripheral
        peripheral.delegate = self
        status = isAutomaticReconnect ? "Đang kết nối lại với CUKTECH…" : "Đang kết nối BLE…"
        central.connect(peripheral, options: nil)
    }

    func scan() {
        guard central.state == .poweredOn else {
            status = "Hãy bật Bluetooth và cấp quyền"
            return
        }
        userRequestedDisconnect = false
        devices.removeAll()
        isScanning = true
        status = "Đang tìm CUKTECH 10 Ultra…"
        central.scanForPeripherals(withServices: nil)
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(15))
            guard let self, self.isScanning else { return }
            self.central.stopScan()
            self.isScanning = false
            self.status = self.devices.isEmpty
                ? "Chưa thấy thiết bị · Đưa củ sạc lại gần iPhone"
                : "Tìm thấy thiết bị BLE · Chọn thiết bị để kết nối"
        }
    }

    func connect(_ id: UUID) {
        guard let item = devices.first(where: { $0.id == id }), let peripheral = item.peripheral else { return }
        userRequestedDisconnect = false
        reconnectTask?.cancel()
        // Save only a device the user explicitly selected; reuse its stable CoreBluetooth identifier.
        UserDefaults.standard.set(id.uuidString, forKey: Self.savedPeripheralKey)
        hasSavedDevice = true
        isAutomaticReconnect = false
        discovered.removeAll()
        latestPacket = "Chưa nhận dữ liệu"
        packetCount = 0
        hasMiotService = false
        isCuktechDevice = false
        firmwareVersion = "Chưa đọc"
        beginConnection(to: peripheral)
    }

    func reconnectSaved() {
        userRequestedDisconnect = false
        reconnectSavedDeviceIfPossible()
    }

    func disconnect() {
        userRequestedDisconnect = true
        reconnectTask?.cancel()
        central.stopScan()
        isScanning = false
        // Explicit disconnect also clears the remembered device, so it will not reconnect unexpectedly.
        UserDefaults.standard.removeObject(forKey: Self.savedPeripheralKey)
        hasSavedDevice = false
        if let peripheral = connectedPeripheral {
            central.cancelPeripheralConnection(peripheral)
        } else {
            isConnecting = false
            status = "Đã ngắt kết nối"
        }
    }

    private func scheduleReconnect() {
        guard !userRequestedDisconnect, hasSavedDevice else { return }
        reconnectTask?.cancel()
        reconnectTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard let self, !Task.isCancelled else { return }
            self.reconnectSavedDeviceIfPossible()
        }
    }
}

struct NearbyDevice: Identifiable {
    let id: UUID
    let name: String
    let rssi: Int
    let peripheral: CBPeripheral?
}

extension BLEManager: CBCentralManagerDelegate {
    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        Task { @MainActor in
            switch central.state {
            case .poweredOn:
                status = "Bluetooth sẵn sàng"
                reconnectSavedDeviceIfPossible()
            case .poweredOff:
                status = "Bluetooth đang tắt"
                isConnecting = false
            case .unauthorized:
                status = "Chưa cấp quyền Bluetooth"
            case .unsupported:
                status = "iPhone không hỗ trợ BLE"
            default:
                status = "Đang kiểm tra Bluetooth"
            }
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        let name = peripheral.name ?? (advertisementData[CBAdvertisementDataLocalNameKey] as? String) ?? "Thiết bị BLE"
        let item = NearbyDevice(id: peripheral.identifier, name: name, rssi: RSSI.intValue, peripheral: peripheral)
        Task { @MainActor in
            if let saved = UserDefaults.standard.string(forKey: Self.savedPeripheralKey),
               peripheral.identifier.uuidString == saved,
               !userRequestedDisconnect, connectedPeripheral == nil, !isConnecting {
                isAutomaticReconnect = true
                beginConnection(to: peripheral)
                return
            }
            if let index = devices.firstIndex(where: { $0.id == item.id }) { devices[index] = item }
            else { devices.append(item) }
            devices.sort { $0.rssi > $1.rssi }
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        Task { @MainActor in
            isConnecting = false
            connectedPeripheral = peripheral
            peripheral.delegate = self
            connectedName = peripheral.name ?? "CUKTECH 10 Ultra"
            status = isAutomaticReconnect
                ? "Đã tự động kết nối · Đang xác minh dịch vụ"
                : "Đã kết nối · Đang xác minh dịch vụ CUKTECH"
            isAutomaticReconnect = false
            peripheral.discoverServices([CuktechMiot.serviceUUID])
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        Task { @MainActor in
            isConnecting = false
            connectedPeripheral = nil
            status = "Chưa kết nối được · Sẽ tự thử lại"
            scheduleReconnect()
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        Task { @MainActor in
            isConnecting = false
            connectedPeripheral = nil
            connectedName = nil
            discovered.removeAll()
            hasMiotService = false
            isCuktechDevice = false
            if userRequestedDisconnect {
                status = "Đã ngắt kết nối"
            } else {
                status = "Mất kết nối · Đang tự kết nối lại…"
                scheduleReconnect()
            }
        }
    }
}

extension BLEManager: CBPeripheralDelegate {
    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        Task { @MainActor in
            guard error == nil else { status = "Không đọc được dịch vụ BLE"; return }
            let services = peripheral.services ?? []
            hasMiotService = services.contains { $0.uuid == CuktechMiot.serviceUUID }
            isCuktechDevice = hasMiotService
            status = hasMiotService
                ? "Đã nhận diện dịch vụ Xiaomi MiOT FE95"
                : "Không thấy dịch vụ FE95 · Có thể không phải CUKTECH 10 Ultra"
            services.forEach { peripheral.discoverCharacteristics(nil, for: $0) }
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        Task { @MainActor in
            guard error == nil else { return }
            for characteristic in service.characteristics ?? [] {
                let properties = characteristic.properties
                var flags: [String] = []
                if properties.contains(.read) { flags.append("Read") }
                if properties.contains(.write) || properties.contains(.writeWithoutResponse) { flags.append("Write") }
                if properties.contains(.notify) || properties.contains(.indicate) { flags.append("Notify") }
                discovered.append(BLECharacteristicInfo(
                    id: characteristic.uuid.uuidString,
                    service: service.uuid.uuidString,
                    properties: flags.isEmpty ? "—" : flags.joined(separator: " · ")
                ))
                if characteristic.uuid == CuktechMiot.firmwareUUID && properties.contains(.read) {
                    peripheral.readValue(for: characteristic)
                }
            }
            status = hasMiotService ? "Đã xác minh FE95 · Đang đọc thông tin thiết bị" : "Đã dò xong dịch vụ BLE"
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        let data = characteristic.value ?? Data()
        let bytes = data.map { String(format: "%02X", $0) }.joined(separator: " ")
        let firmware = characteristic.uuid == CuktechMiot.firmwareUUID
            ? String(data: data, encoding: .utf8)?.trimmingCharacters(in: .controlCharacters) : nil
        Task { @MainActor in
            guard error == nil else { return }
            if let firmware, !firmware.isEmpty {
                firmwareVersion = firmware
                status = "Đã nhận diện CUKTECH MiOT · Firmware \\(firmware)"
            }
            packetCount += 1
            latestPacket = bytes.isEmpty ? "Gói rỗng" : bytes
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?) {
        Task { @MainActor in
            if let error { status = "Lỗi Notify: \\(error.localizedDescription)" }
        }
    }
}
