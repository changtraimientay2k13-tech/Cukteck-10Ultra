import Foundation
import CryptoKit
import CommonCrypto

// Ported from the Android app (MiCrypto.java / AesCcm.java), Apache-2.0.
// Login: HKDF-SHA256(ikm = 12-byte token, salt = appRand‖devRand,
// info = "mible-login-info", L = 64) -> devKey, appKey, devIv, appIv.
struct SessionKeys {
    let devKey: [UInt8]; let appKey: [UInt8]; let devIv: [UInt8]; let appIv: [UInt8]
}

enum MiCrypto {
    static func hmac(_ key: [UInt8], _ data: [UInt8]) -> [UInt8] {
        let mac = HMAC<SHA256>.authenticationCode(for: Data(data), using: SymmetricKey(data: Data(key)))
        return Array(mac)
    }
    static func hkdf(ikm: [UInt8], salt: [UInt8], info: [UInt8], length: Int) -> [UInt8] {
        let prk = hmac(salt, ikm)
        var out: [UInt8] = []; var t: [UInt8] = []; var round: UInt8 = 0
        while out.count < length {
            round += 1
            t = hmac(prk, t + info + [round])
            out += t
        }
        return Array(out.prefix(length))
    }
    static func deriveLogin(token: [UInt8], appRand: [UInt8], devRand: [UInt8]) -> SessionKeys? {
        guard token.count == 12, appRand.count == 16, devRand.count == 16 else { return nil }
        let out = hkdf(ikm: token, salt: appRand + devRand,
                       info: Array("mible-login-info".utf8), length: 64)
        return SessionKeys(devKey: Array(out[0..<16]), appKey: Array(out[16..<32]),
                           devIv: Array(out[32..<36]), appIv: Array(out[36..<40]))
    }
    static func constantTimeEquals(_ a: [UInt8], _ b: [UInt8]) -> Bool {
        guard a.count == b.count else { return false }
        var diff: UInt8 = 0
        for i in a.indices { diff |= a[i] ^ b[i] }
        return diff == 0
    }
}

// AES-CCM (RFC 3610), 12-byte nonce, 4-byte tag, empty AAD — same as Android.
struct AesCcm {
    let key: [UInt8]; let tagLen = 4
    private func block(_ input: [UInt8]) -> [UInt8] {
        var out = [UInt8](repeating: 0, count: 16)
        var moved = 0
        _ = CCCrypt(CCOperation(kCCEncrypt), CCAlgorithm(kCCAlgorithmAES),
                    CCOptions(kCCOptionECBMode), key, key.count, nil,
                    input, input.count, &out, out.count, &moved)
        return out
    }
    private func absorb(_ x0: [UInt8], _ data: [UInt8]) -> [UInt8] {
        var x = x0; var off = 0
        while off < data.count {
            var b = [UInt8](repeating: 0, count: 16)
            let n = min(16, data.count - off)
            for i in 0..<n { b[i] = data[off + i] }
            for i in 0..<16 { b[i] ^= x[i] }
            x = block(b); off += n
        }
        return x
    }
    private func cbcMac(nonce: [UInt8], msg: [UInt8]) -> [UInt8] {
        var x = [UInt8](repeating: 0, count: 16)
        x[0] = UInt8(((tagLen - 2) / 2) << 3 | 2)
        for i in 0..<12 { x[1 + i] = nonce[i] }
        x[13] = UInt8((msg.count >> 16) & 0xff); x[14] = UInt8((msg.count >> 8) & 0xff)
        x[15] = UInt8(msg.count & 0xff)
        return absorb(block(x), msg)
    }
    private func ctr(nonce: [UInt8], data: [UInt8], start: Int) -> [UInt8] {
        var out = [UInt8](repeating: 0, count: data.count)
        var off = 0; var counter = start
        while off < data.count {
            var a = [UInt8](repeating: 0, count: 16)
            a[0] = 2
            for i in 0..<12 { a[1 + i] = nonce[i] }
            a[13] = UInt8((counter >> 16) & 0xff); a[14] = UInt8((counter >> 8) & 0xff)
            a[15] = UInt8(counter & 0xff)
            let s = block(a)
            let n = min(16, data.count - off)
            for i in 0..<n { out[off + i] = data[off + i] ^ s[i] }
            off += n; counter += 1
        }
        return out
    }
    func encrypt(nonce: [UInt8], plaintext: [UInt8]) -> [UInt8] {
        let mac = cbcMac(nonce: nonce, msg: plaintext)
        let ct = ctr(nonce: nonce, data: plaintext, start: 1)
        let s0 = ctr(nonce: nonce, data: [UInt8](repeating: 0, count: tagLen), start: 0)
        return ct + (0..<tagLen).map { mac[$0] ^ s0[$0] }
    }
    func decrypt(nonce: [UInt8], ctAndTag: [UInt8]) -> [UInt8]? {
        guard ctAndTag.count >= tagLen else { return nil }
        let ct = Array(ctAndTag.dropLast(tagLen)); let tag = Array(ctAndTag.suffix(tagLen))
        let pt = ctr(nonce: nonce, data: ct, start: 1)
        let mac = cbcMac(nonce: nonce, msg: pt)
        let s0 = ctr(nonce: nonce, data: [UInt8](repeating: 0, count: tagLen), start: 0)
        var diff: UInt8 = 0
        for i in 0..<tagLen { diff |= (mac[i] ^ s0[i]) ^ tag[i] }
        return diff == 0 ? pt : nil
    }
}

extension Array where Element == UInt8 {
    var hexString: String { map { String(format: "%02x", $0) }.joined() }
    static func fromHex(_ s: String) -> [UInt8]? {
        let clean = s.filter { !$0.isWhitespace && $0 != ":" && $0 != "-" }
        guard clean.count % 2 == 0 else { return nil }
        var out: [UInt8] = []; var idx = clean.startIndex
        while idx < clean.endIndex {
            let next = clean.index(idx, offsetBy: 2)
            guard let b = UInt8(clean[idx..<next], radix: 16) else { return nil }
            out.append(b); idx = next
        }
        return out
    }
}
