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
        status = "Đang quét thiết bị BLE…"
        central.scanForPeripherals(withServices: nil)
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(15))
            guard let self, self.isScanning else { return }
            self.central.stopScan()
            self.isScanning = false
            self.status = self.devices.isEmpty ? "Không tìm thấy thiết bị" : "Chọn thiết bị để kết nối"
        }
    }

    func connect(_ id: UUID) {
        guard let item = devices.first(where: { $0.id == id }), let p = item.peripheral else { return }
        central.stopScan()
        isScanning = false
        discovered.removeAll()
        latestPacket = "Đang chờ gói dữ liệu BLE…"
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
            status = "Đã kết nối · Đang dò dịch vụ và đặc tính"
            peripheral.discoverServices(nil)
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
            status = "Đã ngắt kết nối · Sẵn sàng quét lại"
        }
    }
}

extension BLEManager: CBPeripheralDelegate {
    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        Task { @MainActor in
            guard error == nil else { status = "Không đọc được dịch vụ BLE"; return }
            let services = peripheral.services ?? []
            status = services.isEmpty ? "Không tìm thấy dịch vụ BLE" : "Tìm thấy \(services.count) dịch vụ · Đang dò đặc tính"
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
                if p.contains(.notify) || p.contains(.indicate) { peripheral.setNotifyValue(true, for: c) }
                else if p.contains(.read) { peripheral.readValue(for: c) }
            }
            status = "Đã dò xong · \(discovered.count) đặc tính · Chưa giải mã giao thức"
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        let bytes = (characteristic.value ?? Data()).map { String(format: "%02X", $0) }.joined(separator: " ")
        Task { @MainActor in
            guard error == nil else { return }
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
