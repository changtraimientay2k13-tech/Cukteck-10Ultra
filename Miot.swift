import Foundation

// MIOT property wire format (siid = 2), ported from MiotProperties.java /
// MiProto.java / PortTelemetry.java / PortProtocol.java (Apache-2.0).
enum Piid {
    static let sceneMode = 0x05, screenSaveTime = 0x06, countdownC1 = 0x09
    static let usbAAlwaysOn = 0x0f, portCtl = 0x10
    static let screenOffIdle = 0x13, screenDirLock = 0x14
    static let bulk = [1, 2, 3, 4, 0x05, 0x06, 0x07, 0x0d, 0x0f, 0x10, 0x11, 0x12, 0x13, 0x14, 0x15]
}

struct PropValue { let piid: Int; let status: Int; let value: UInt32 }

enum Miot {
    static func encodeGet(seq: Int, piids: [Int]) -> [UInt8] {
        var b: [UInt8] = [0x33, 0x20, UInt8(seq & 0xff), UInt8((seq >> 8) & 0xff), 0x02, UInt8(piids.count)]
        for p in piids { b += [2, UInt8(p & 0xff), UInt8((p >> 8) & 0xff)] }
        return b
    }
    static func encodeSet(seq: Int, piid: Int, type: UInt8, marker: UInt8, value: UInt32, size: Int) -> [UInt8] {
        var b: [UInt8] = [0x0c, 0x20, UInt8(seq & 0xff), UInt8((seq >> 8) & 0xff), 0, 1,
                          2, UInt8(piid & 0xff), UInt8((piid >> 8) & 0xff), type, marker]
        for i in 0..<size { b.append(UInt8((value >> UInt32(8 * i)) & 0xff)) }
        return b
    }
    static func encodeSetBool(seq: Int, piid: Int, _ v: Bool) -> [UInt8] {
        encodeSet(seq: seq, piid: piid, type: 0x01, marker: 0x00, value: v ? 1 : 0, size: 1)
    }
    static func encodeSetU8(seq: Int, piid: Int, _ v: Int) -> [UInt8] {
        encodeSet(seq: seq, piid: piid, type: 0x01, marker: 0x10, value: UInt32(v & 0xff), size: 1)
    }
    static func encodeSetU16(seq: Int, piid: Int, _ v: Int) -> [UInt8] {
        encodeSet(seq: seq, piid: piid, type: 0x02, marker: 0x30, value: UInt32(v & 0xffff), size: 2)
    }
    private static func sizeOf(_ t: UInt8) -> Int? {
        switch t { case 0x01: return 1; case 0x02: return 2; case 0x04: return 4; default: return nil }
    }
    private static func le16(_ d: [UInt8], _ o: Int) -> Int { Int(d[o]) | Int(d[o + 1]) << 8 }
    private static func parseEntries(_ pt: [UInt8], count: Int, withStatus: Bool) -> [PropValue]? {
        var out: [PropValue] = []; var i = 6
        for _ in 0..<count {
            let prefix = withStatus ? 7 : 5
            guard i + prefix <= pt.count else { return nil }
            let piid = le16(pt, i + 1)
            let status = withStatus ? le16(pt, i + 3) : 0
            let type = pt[i + (withStatus ? 5 : 3)]
            let valueOffset = i + prefix
            guard let size = sizeOf(type), valueOffset + size <= pt.count else { return nil }
            var value: UInt32 = 0
            for b in (0..<size).reversed() { value = (value << 8) | UInt32(pt[valueOffset + b]) }
            out.append(PropValue(piid: piid, status: status, value: value))
            i = valueOffset + size
        }
        return i == pt.count ? out : nil
    }
    static func parseResponse(_ pt: [UInt8]) -> [PropValue]? {
        guard pt.count >= 6, pt[1] == 0x20, pt[0] != 0x0f, pt[0] != 0x0c else { return nil }
        return parseEntries(pt, count: Int(pt[5]), withStatus: true)
    }
    static func parseNotification(_ pt: [UInt8]) -> [PropValue]? {
        guard pt.count >= 6, pt[1] == 0x20, pt[0] == 0x0f || pt[0] == 0x0c else { return nil }
        if pt[0] == 0x0c && pt[4] != 0x04 { return nil }
        return parseEntries(pt, count: Int(pt[5]), withStatus: false)
    }
    static func nonce(iv: [UInt8], counter: Int) -> [UInt8] {
        iv + [0, 0, 0, 0, UInt8(counter & 0xff), UInt8((counter >> 8) & 0xff), 0, 0]
    }
}

struct PortSample: Equatable {
    var voltage = 0.0; var current = 0.0; var inUse = false
    var power: Double { (voltage * current * 100).rounded() / 100 }
    static func decode(_ raw: UInt32) -> PortSample {
        PortSample(voltage: Double((raw >> 24) & 0xff) / 10,
                   current: Double((raw >> 16) & 0xff) / 10,
                   inUse: raw & 1 != 0)
    }
}

enum PortProtocol {
    static func label(port: Int, word: UInt32) -> String? {
        let shift: UInt32 = port % 2 == 0 ? 16 : 0
        let half = (word >> shift) & 0xffff
        let code = Int(half >> 8); let detail = Int(half & 0xff)
        if code == 0 { return nil }
        if port < 2 && code == 7 { return "PD cố định" + (detail > 0 ? " · giới hạn \(detail) W" : "") }
        if port < 2 && code == 8 { return "PD PPS" + (detail > 0 ? " · giới hạn \(detail) W" : "") }
        if port < 2 && code == 9 { return "miPPS" }
        if port == 3 && code == 2 { return "QC" }
        switch code {
        case 1, 2: return "5V"; case 3: return "QC"; case 4: return "AFC"
        case 5: return "FCP"; case 6: return "SCP"; case 7: return "PD"
        case 8, 9: return "PPS"; case 10: return "UFCS"; default: return nil
        }
    }
}
