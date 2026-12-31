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
    private var central: CBCentralManager!
    private var connectedPeripheral: CBPeripheral?

    override init() {
        super.init()
        central = CBCentralManager(delegate: self, queue: .main)
    }

    func scan() {
        guard central.state == .poweredOn else { status = "Hãy bật Bluetooth và cấp quyền"; return }
        devices.removeAll()
        isScanning = true
        status = "Đang tìm CUKTECH 10 Ultra…"
        central.scanForPeripherals(withServices: nil)
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(15))
            guard let self, self.isScanning else { return }
            self.central.stopScan()
            self.isScanning = false
            self.status = self.devices.isEmpty ? "Chưa thấy thiết bị · Đưa củ sạc lại gần iPhone" : "Tìm thấy thiết bị BLE · Chọn để kiểm tra"
        }
    }

    func connect(_ id: UUID) {
        guard let item = devices.first(where: { $0.id == id }), let p = item.peripheral else { return }
        central.stopScan()
        isScanning = false
        discovered.removeAll()
        latestPacket = "Chưa nhận dữ liệu"
        packetCount = 0
        hasMiotService = false
        isCuktechDevice = false
        firmwareVersion = "Chưa đọc"
        connectedPeripheral = p
        p.delegate = self
        status = "Đang kết nối BLE…"
        central.connect(p)
    }

    func disconnect() {
        if let p = connectedPeripheral { central.cancelPeripheralConnection(p) }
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
            case .poweredOn: status = "Bluetooth sẵn sàng"
            case .poweredOff: status = "Bluetooth đang tắt"
            case .unauthorized: status = "Chưa cấp quyền Bluetooth"
            case .unsupported: status = "iPhone không hỗ trợ BLE"
            default: status = "Đang kiểm tra Bluetooth"
            }
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        let name = peripheral.name ?? (advertisementData[CBAdvertisementDataLocalNameKey] as? String) ?? "Thiết bị BLE"
        let item = NearbyDevice(id: peripheral.identifier, name: name, rssi: RSSI.intValue, peripheral: peripheral)
        Task { @MainActor in
            if let i = devices.firstIndex(where: { $0.id == item.id }) { devices[i] = item }
            else { devices.append(item) }
            devices.sort { $0.rssi > $1.rssi }
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        Task { @MainActor in
            connectedPeripheral = peripheral
            peripheral.delegate = self
            connectedName = peripheral.name ?? "Thiết bị BLE"
            status = "Đã kết nối · Đang xác minh dịch vụ CUKTECH"
            peripheral.discoverServices([CuktechMiot.serviceUUID])
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        Task { @MainActor in status = "Kết nối thất bại · Hãy quét lại" }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        Task { @MainActor in
            connectedPeripheral = nil
            connectedName = nil
            discovered.removeAll()
            hasMiotService = false
            isCuktechDevice = false
            status = "Đã ngắt kết nối · Sẵn sàng quét lại"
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
            status = hasMiotService ? "Đã nhận diện dịch vụ Xiaomi MiOT FE95" : "Không thấy dịch vụ FE95 · Có thể không phải CUKTECH 10 Ultra"
            services.forEach { peripheral.discoverCharacteristics(nil, for: $0) }
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        Task { @MainActor in
            guard error == nil else { return }
            for c in service.characteristics ?? [] {
                let p = c.properties
                var flags: [String] = []
                if p.contains(.read) { flags.append("Read") }
                if p.contains(.write) || p.contains(.writeWithoutResponse) { flags.append("Write") }
                if p.contains(.notify) || p.contains(.indicate) { flags.append("Notify") }
                discovered.append(BLECharacteristicInfo(id: c.uuid.uuidString, service: service.uuid.uuidString,
                    properties: flags.isEmpty ? "—" : flags.joined(separator: " · ")))
                if c.uuid == CuktechMiot.firmwareUUID && p.contains(.read) { peripheral.readValue(for: c) }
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
                status = "Đã nhận diện CUKTECH MiOT · Firmware \(firmware)"
            }
            packetCount += 1
            latestPacket = bytes.isEmpty ? "Gói rỗng" : bytes
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?) {
        Task { @MainActor in
            if let error { status = "Lỗi Notify: \(error.localizedDescription)" }
        }
    }
}
