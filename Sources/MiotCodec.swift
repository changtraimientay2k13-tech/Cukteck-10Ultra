import Foundation
import CoreBluetooth

/// Parses authenticated/decrypted MIoT payloads only; never feed encrypted BLE bytes here.
struct CuktechPortReading: Identifiable, Equatable {
    let index: Int
    let state: UInt8
    let hardwareCode: UInt8
    let currentAmps: Double
    let voltageVolts: Double
    var id: Int { index }
    var name: String { index == 4 ? "A" : "C\(index)" }
    var watts: Double { (currentAmps * voltageVolts * 10).rounded(.toNearestOrEven) / 10 }
    var isActive: Bool { state != 0 || currentAmps > 0 || voltageVolts > 0 }
    static func decode(_ bytes: [UInt8], port: Int) -> CuktechPortReading? {
        guard (1...4).contains(port), bytes.count >= 4 else { return nil }
        return CuktechPortReading(index: port, state: bytes[0], hardwareCode: bytes[1],
            currentAmps: Double(bytes[2]) / 10.0, voltageVolts: Double(bytes[3]) / 10.0)
    }
}

struct MiotPropertyFrame {
    let sequence: UInt8
    let opcode: UInt8
    let serviceID: UInt8
    let propertyID: UInt16
    let errorCode: UInt16
    let value: [UInt8]
    static func parse(_ bytes: [UInt8]) -> MiotPropertyFrame? {
        guard bytes.count >= 13, bytes[1] == 0x20 else { return nil }
        let n = Int(bytes[11]), start = 13
        guard bytes.count >= start + n else { return nil }
        return MiotPropertyFrame(sequence: bytes[2], opcode: bytes[4], serviceID: bytes[6],
            propertyID: UInt16(bytes[7]) | (UInt16(bytes[8]) << 8),
            errorCode: (UInt16(bytes[9]) << 8) | UInt16(bytes[10]),
            value: Array(bytes[start..<(start + n)]))
    }
    var isPush: Bool { opcode == 0x04 }
    var isGetResult: Bool { opcode == 0x03 }
}

enum CuktechMiot {
    static func uuid(_ short: String) -> String {
        String(format: "000000%@-0000-1000-8000-00805F9B34FB", short).lowercased()
    }
    static let serviceUUID = CBUUID(string: "FE95")
    static let firmwareUUID = CBUUID(string: "00000004-0000-1000-8000-00805F9B34FB")
    static let deviceInfoUUID = CBUUID(string: "0000001C-0000-1000-8000-00805F9B34FB")
    static let authControlUUID = CBUUID(string: "00000010-0000-1000-8000-00805F9B34FB")
    static let authDataUUID = CBUUID(string: "00000019-0000-1000-8000-00805F9B34FB")
    static let commandSendUUID = CBUUID(string: "0000001A-0000-1000-8000-00805F9B34FB")
    static let commandReceiveUUID = CBUUID(string: "0000001B-0000-1000-8000-00805F9B34FB")
}
