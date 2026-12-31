import Foundation
import CoreBluetooth

@MainActor
final class BLEManager: NSObject, ObservableObject {
    @Published var status = "Đang kiểm tra Bluetooth"
    @Published var isScanning = false
    @Published var devices: [NearbyDevice] = []
    @Published var connectedName: String?
    private var central: CBCentralManager!

    override init() {
        super.init()
        central = CBCentralManager(delegate: self, queue: .main)
    }

    func scan() {
        guard central.state == .poweredOn else {
            status = "Hãy bật Bluetooth và cấp quyền"
            return
        }
        devices.removeAll()
        isScanning = true
        status = "Đang quét thiết bị BLE…"
        central.scanForPeripherals(withServices: nil)
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(12))
            guard let self, self.isScanning else { return }
            self.central.stopScan()
            self.isScanning = false
            self.status = self.devices.isEmpty ? "Không tìm thấy thiết bị" : "Chọn thiết bị để kết nối"
        }
    }

    func connect(_ id: UUID) {
        guard let device = devices.first(where: { $0.id == id }),
              let peripheral = device.peripheral else { return }
        central.stopScan()
        isScanning = false
        status = "Đang kết nối BLE…"
        central.connect(peripheral)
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

    nonisolated func centralManager(_ central: CBCentralManager,
        didDiscover peripheral: CBPeripheral,
        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        let name = peripheral.name ??
            (advertisementData[CBAdvertisementDataLocalNameKey] as? String) ??
            "Thiết bị BLE"
        let item = NearbyDevice(id: peripheral.identifier, name: name,
                                rssi: RSSI.intValue, peripheral: peripheral)
        Task { @MainActor in
            if let i = devices.firstIndex(where: { $0.id == item.id }) {
                devices[i] = item
            } else {
                devices.append(item)
            }
            devices.sort { $0.rssi > $1.rssi }
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager,
        didConnect peripheral: CBPeripheral) {
        Task { @MainActor in
            connectedName = peripheral.name ?? "CUKTECH"
            status = "Đã kết nối BLE · Chờ xác thực giao thức"
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager,
        didFailToConnect peripheral: CBPeripheral, error: Error?) {
        Task { @MainActor in status = "Kết nối thất bại · Hãy quét lại" }
    }

    nonisolated func centralManager(_ central: CBCentralManager,
        didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        Task { @MainActor in
            connectedName = nil
            status = "Mất kết nối · Sẵn sàng quét lại"
        }
    }
}
