import Foundation
import CoreBluetooth

// CoreBluetooth port of MiController.java: FE95 service, a4 greeting,
// CMD_LOGIN + app_rand, mutual HMAC, then encrypted MIOT parcels.
final class BLEManager: NSObject, ObservableObject {
    @Published var connected = false
    @Published var connecting = false
    @Published var ready = false
    @Published var status = "Chưa kết nối"
    @Published var errorText: String?
    @Published var ports: [PortSample] = Array(repeating: PortSample(), count: 4)
    @Published var props: [Int: UInt32] = [:]
    @Published var firmware: String?

    private let serviceUUID = CBUUID(string: "0000FE95-0000-1000-8000-00805F9B34FB")
    private let upnpUUID = CBUUID(string: "00000010-0000-1000-8000-00805F9B34FB")
    private let avdtpUUID = CBUUID(string: "00000019-0000-1000-8000-00805F9B34FB")
    private let miotWriteUUID = CBUUID(string: "0000001A-0000-1000-8000-00805F9B34FB")
    private let miotNotifyUUID = CBUUID(string: "0000001B-0000-1000-8000-00805F9B34FB")
    private let fwUUID = CBUUID(string: "00000004-0000-1000-8000-00805F9B34FB")

    private var central: CBCentralManager!
    private var peripheral: CBPeripheral?
    private var chars: [CBUUID: CBCharacteristic] = [:]
    private var token: [UInt8] = []
    private var keys: SessionKeys?
    private var appRand: [UInt8] = []
    private var greetCount = 0
    private var subscribed: Set<CBUUID> = []
    private var subscribeThen: [CBUUID: () -> Void] = [:]
    private var waitChan: CBUUID?
    private var waitMatch: (([UInt8]) -> Bool)?
    private var waitThen: (([UInt8]) -> Void)?
    private var waitTimer: Timer?
    private var seq = 1
    private var txCounter = 0
    private var rxCounter = 0
    private var rxWindow: UInt64 = 0
    private var inExpected = 0
    private var inParts: [Int: [UInt8]] = [:]
    private var inCounter = -1
    private var deferred: [(Int, [UInt8])] = []
    private var pollTimer: Timer?
    private var userClosing = false

    private struct Request {
        let plaintext: [UInt8]; let seq: Int
        let expectInit: Bool
        let completion: (([UInt8]?) -> Void)?
    }
    private var queue: [Request] = []
    private var active: Request?
    private var sendBusy = false
    private var responseAfterSend: [UInt8]?

    override init() {
        super.init()
        central = CBCentralManager(delegate: self, queue: .main)
    }

    // MARK: public API
    func connect(tokenHex: String) {
        guard let t = [UInt8].fromHex(tokenHex), t.count == 12 else {
            errorText = "Mã token phải gồm 24 ký tự hex (12 byte)."; return
        }
        token = t; errorText = nil; connecting = true; userClosing = false
        status = "Đang tìm củ sạc…"
        if central.state == .poweredOn { startScan() }
    }
    func disconnect() {
        userClosing = true; stopPoll(); queue.removeAll(); active = nil
        if let p = peripheral { central.cancelPeripheralConnection(p) }
        resetLink(); status = "Chưa kết nối"
    }
    private func resetLink() {
        connected = false; connecting = false; ready = false
        keys = nil; chars = [:]; subscribed = []; subscribeThen = [:]
        txCounter = 0; rxCounter = 0; rxWindow = 0; inExpected = 0; inParts = [:]
        clearWait(); peripheral = nil
    }
    private func startScan() {
        central.scanForPeripherals(withServices: [serviceUUID],
                                   options: [CBCentralManagerScanOptionAllowDuplicatesKey: false])
        DispatchQueue.main.asyncAfter(deadline: .now() + 20) { [weak self] in
            guard let self, self.connecting, self.peripheral == nil else { return }
            self.central.stopScan(); self.connecting = false
            self.errorText = "Không tìm thấy củ sạc. Anh cắm điện củ sạc, đóng Xiaomi Home rồi thử lại."
            self.status = "Chưa kết nối"
        }
    }
    private func write(_ uuid: CBUUID, _ data: [UInt8]) {
        guard let p = peripheral, let c = chars[uuid] else { return }
        let type: CBCharacteristicWriteType = c.properties.contains(.write) ? .withResponse : .withoutResponse
        p.writeValue(Data(data), for: c, type: type)
    }
    private func subscribe(_ uuid: CBUUID, then: @escaping () -> Void) {
        if subscribed.contains(uuid) { then(); return }
        subscribeThen[uuid] = then
        if let p = peripheral, let c = chars[uuid] { p.setNotifyValue(true, for: c) }
        armWait(10, "hết thời gian chờ mở kênh Bluetooth")
    }
    private func armWait(_ seconds: TimeInterval, _ message: String) {
        waitTimer?.invalidate()
        waitTimer = Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { [weak self] _ in
            self?.fail(message)
        }
    }
    private func clearWait() {
        waitTimer?.invalidate(); waitTimer = nil
        waitChan = nil; waitMatch = nil; waitThen = nil
    }
    private func waitFrame(_ chan: CBUUID, timeout: TimeInterval = 10,
                           match: @escaping ([UInt8]) -> Bool, then: @escaping ([UInt8]) -> Void) {
        waitChan = chan; waitMatch = match; waitThen = then
        armWait(timeout, "hết thời gian chờ củ sạc trả lời")
    }
    private func fail(_ message: String) {
        if userClosing { return }
        errorText = message; status = "Chưa kết nối"; stopPoll()
        queue.removeAll(); active = nil
        if let p = peripheral { central.cancelPeripheralConnection(p) }
        resetLink()
    }

    // MARK: login sequence
    private func stepGreet() {
        status = "Đang chào củ sạc…"; greetCount = 0
        write(upnpUUID, [0xa4]); waitChallenge()
    }
    private func waitChallenge() {
        waitFrame(avdtpUUID, match: { $0.count >= 3 && $0[0] == 0 && $0[1] == 0 && $0[2] == 0x04 }) { [weak self] f in
            guard let self else { return }
            var echo = f; echo[2] = 0x05
            self.write(self.avdtpUUID, echo); self.greetCount += 1
            if self.greetCount < 2 { self.waitChallenge() }
            else { self.subscribe(self.upnpUUID) { self.stepLogin() } }
        }
    }
    private func stepLogin() {
        status = "Đang đăng nhập củ sạc…"
        appRand = (0..<16).map { _ in UInt8.random(in: 0...255) }
        write(upnpUUID, [0x24, 0, 0, 0])
        sendAuthParcel(announcement: [0, 0, 0, 0x0b], data: appRand) { [weak self] in
            self?.recvVariant(code: 0x0d) { devRand in
                guard let self, devRand.count == 16 else { self?.fail("Số ngẫu nhiên của củ sạc sai độ dài."); return }
                self.recvVariant(code: 0x0c) { devInfo in
                    guard devInfo.count == 32,
                          let k = MiCrypto.deriveLogin(token: self.token, appRand: self.appRand, devRand: devRand)
                    else { self.fail("Chữ ký bảo mật của củ sạc sai."); return }
                    let expect = MiCrypto.hmac(k.devKey, devRand + self.appRand)
                    guard MiCrypto.constantTimeEquals(expect, devInfo) else {
                        self.fail("Chữ ký bảo mật không khớp. Mã token sai hoặc củ sạc chưa gắn tài khoản."); return
                    }
                    self.keys = k
                    let appInfo = MiCrypto.hmac(k.appKey, self.appRand + devRand)
                    self.sendAuthParcel(announcement: [0, 0, 0, 0x0a], data: appInfo) { [weak self] in
                        guard let self else { return }
                        self.waitFrame(self.upnpUUID, match: { $0 == [0x21, 0, 0, 0] }) { [weak self] _ in
                            self?.stepAfterLogin()
                        }
                    }
                }
            }
        }
    }
    private func stepAfterLogin() {
        status = "Đang vào phiên điều khiển…"
        subscribe(miotWriteUUID) { [weak self] in
            self?.subscribe(self!.miotNotifyUUID) { self?.stepMiotInit() }
        }
    }
    private func stepMiotInit() {
        let s = nextSeq()
        let req: [UInt8] = [0x05, 0x20, UInt8(s & 0xff), UInt8((s >> 8) & 0xff), 0xf0]
        enqueue(Request(plaintext: req, seq: s, expectInit: true) { [weak self] pt in
            guard let self else { return }
            guard pt == req else { self.fail("Củ sạc trả lời lạ khi mở phiên điều khiển."); return }
            self.ready = true; self.connecting = false; self.status = "Đã kết nối"
            self.refresh(); self.readCountdowns(); self.startPoll()
        })
    }
    private func sendAuthParcel(announcement: [UInt8], data: [UInt8], then: @escaping () -> Void) {
        let chunk = 18
        var frames: [[UInt8]] = []
        var off = 0
        while off < data.count { frames.append(Array(data[off..<min(off + chunk, data.count)])); off += chunk }
        if frames.isEmpty { frames = [[]] }
        write(avdtpUUID, announcement + [UInt8(frames.count & 0xff), UInt8((frames.count >> 8) & 0xff)])
        waitFrame(avdtpUUID, match: { $0 == [0, 0, 1, 1] }) { [weak self] _ in
            guard let self else { return }
            for (i, f) in frames.enumerated() {
                self.write(self.avdtpUUID, [UInt8((i + 1) & 0xff), UInt8(((i + 1) >> 8) & 0xff)] + f)
            }
            self.waitFrame(self.avdtpUUID, match: { $0 == [0, 0, 1, 0] }) { _ in then() }
        }
    }
    private func recvVariant(code: UInt8, then: @escaping ([UInt8]) -> Void) {
        waitFrame(avdtpUUID, match: { $0.count >= 4 }) { [weak self] f in
            guard let self else { return }
            guard f[3] == code else { self.fail("Củ sạc trả mã xác thực lạ."); return }
            if f[2] == 0x02 {
                self.write(self.avdtpUUID, [0, 0, 3, 0]); then(Array(f.dropFirst(4)))
            } else if f[2] == 0x00 {
                guard f.count >= 6 else { self.fail("Thông báo xác thực bị thiếu."); return }
                let n = Int(f[4]) | Int(f[5]) << 8
                guard n >= 1, n <= 64 else { self.fail("Số gói xác thực không đúng."); return }
                self.write(self.avdtpUUID, [0, 0, 1, 1])
                self.collectAuth(expected: n, parts: [:], then: then)
            } else { self.fail("Mã xác thực lạ.") }
        }
    }
    private func collectAuth(expected: Int, parts: [Int: [UInt8]], then: @escaping ([UInt8]) -> Void) {
        waitFrame(avdtpUUID, match: { $0.count >= 2 }) { [weak self] f in
            guard let self else { return }
            let idx = Int(f[0]) | Int(f[1]) << 8
            guard idx >= 1, idx <= expected, parts[idx] == nil else { self.fail("Gói xác thực không đúng."); return }
            var next = parts; next[idx] = Array(f.dropFirst(2))
            if next.count == expected {
                self.write(self.avdtpUUID, [0, 0, 1, 0])
                then((1...expected).flatMap { next[$0] ?? [] })
            } else { self.collectAuth(expected: expected, parts: next, then: then) }
        }
    }

    // MARK: MIOT requests
    private func nextSeq() -> Int { let v = seq; seq = (seq + 1) & 0xffff; if seq == 0 { seq = 1 }; return v }
    private func enqueue(_ r: Request) { queue.append(r); pump() }
    private func pump() {
        guard active == nil, !queue.isEmpty, let keys else { return }
        let r = queue.removeFirst(); active = r
        let counter = txCounter; txCounter += 1
        let ct = AesCcm(key: keys.appKey).encrypt(nonce: Miot.nonce(iv: keys.appIv, counter: counter),
                                                  plaintext: r.plaintext)
        let cap = 18
        var parcels: [[UInt8]] = []; var off = 0
        while off < ct.count {
            let chunk = Array(ct[off..<min(off + cap, ct.count)])
            let idx = parcels.count + 1
            parcels.append([UInt8(idx & 0xff), UInt8((idx >> 8) & 0xff),
                            UInt8(counter & 0xff), UInt8((counter >> 8) & 0xff)] + chunk)
            off += cap
        }
        sendBusy = true; responseAfterSend = nil
        write(miotWriteUUID, [0, 0, 0, 0, UInt8(parcels.count & 0xff), UInt8((parcels.count >> 8) & 0xff)])
        waitFrame(miotWriteUUID, timeout: 6, match: { $0 == [0, 0, 1, 1] }) { [weak self] _ in
            guard let self else { return }
            for p in parcels { self.write(self.miotWriteUUID, p) }
            self.waitFrame(self.miotWriteUUID, timeout: 6, match: { $0 == [0, 0, 1, 0] }) { [weak self] _ in
                guard let self else { return }
                self.sendBusy = false
                if let pt = self.responseAfterSend {
                    self.responseAfterSend = nil; self.finishActive(pt)
                } else {
                    // response deadline
                    self.waitTimer?.invalidate()
                    self.waitTimer = Timer.scheduledTimer(withTimeInterval: 8, repeats: false) { [weak self] _ in
                        self?.finishActive(nil)
                    }
                }
            }
        }
    }
    private func finishActive(_ pt: [UInt8]?) {
        waitTimer?.invalidate(); waitTimer = nil
        let r = active; active = nil
        r?.completion?(pt)
        pump()
    }
    func getProps(_ piids: [Int], completion: ((Bool) -> Void)? = nil) {
        guard ready else { completion?(false); return }
        let s = nextSeq()
        enqueue(Request(plaintext: Miot.encodeGet(seq: s, piids: piids), seq: s, expectInit: false) { [weak self] pt in
            guard let self, let pt, let values = Miot.parseResponse(pt) else { completion?(false); return }
            self.apply(values); completion?(true)
        })
    }
    func setProp(_ plaintext: (Int) -> [UInt8], piid: Int, optimistic: UInt32?,
                 completion: ((Bool) -> Void)? = nil) {
        guard ready else { completion?(false); return }
        if let optimistic { props[piid] = optimistic }
        let s = nextSeq()
        enqueue(Request(plaintext: plaintext(s), seq: s, expectInit: false) { [weak self] pt in
            guard let self else { completion?(false); return }
            let ok = pt != nil && pt!.count >= 2 && pt![0] == 0x0b
            if ok { self.getProps([piid]) }
            completion?(ok)
        })
    }
    func refresh() { getProps(Piid.bulk) }
    func readCountdowns() { getProps([9, 10, 11, 12]) }
    private func startPoll() {
        stopPoll()
        pollTimer = Timer.scheduledTimer(withTimeInterval: 0.45, repeats: true) { [weak self] _ in
            guard let self, self.ready, self.active == nil, self.queue.isEmpty else { return }
            self.getProps([4, 3, 2, 1])
        }
    }
    private func stopPoll() { pollTimer?.invalidate(); pollTimer = nil }

    private func apply(_ values: [PropValue]) {
        for v in values where v.status == 0 {
            if (1...4).contains(v.piid) {
                var sample = PortSample.decode(v.value)
                let prev = ports[v.piid - 1]
                // Unplug goes straight to 0, no intermediate number (port A decay).
                if sample.current < 0.05 || sample.power < 0.1 ||
                    (v.piid == 4 && prev.power > 1 && sample.current <= 0.2 && sample.power < prev.power * 0.25) {
                    sample = PortSample(voltage: 0, current: 0, inUse: false)
                }
                if ports[v.piid - 1] != sample { ports[v.piid - 1] = sample }
            } else {
                props[v.piid] = v.value
            }
        }
    }

    // MARK: inbound MIOT
    private func handleMiot(_ data: [UInt8]) {
        if inExpected > 0 { collectParcel(data); return }
        if data.count >= 6, Array(data[0..<4]) == [0, 0, 2, 0] {
            write(miotNotifyUUID, [0, 0, 3, 0])
            processFrame(counter: Int(data[4]) | Int(data[5]) << 8, ct: Array(data.dropFirst(6)))
        } else if data.count >= 6, Array(data[0..<4]) == [0, 0, 0, 0] {
            let n = Int(data[4]) | Int(data[5]) << 8
            guard n >= 1, n <= 64 else { fail("Số gói dữ liệu không đúng."); return }
            write(miotNotifyUUID, [0, 0, 1, 1])
            inExpected = n; inParts = [:]; inCounter = -1
        }
    }
    private func collectParcel(_ data: [UInt8]) {
        if data.count >= 6, Array(data[0..<4]) == [0, 0, 2, 0] {
            write(miotNotifyUUID, [0, 0, 3, 0])
            deferred.append((Int(data[4]) | Int(data[5]) << 8, Array(data.dropFirst(6))))
            return
        }
        guard data.count >= 2 else { return }
        let idx = Int(data[0]) | Int(data[1]) << 8
        guard idx >= 1, idx <= inExpected, inParts[idx] == nil else { fail("Gói dữ liệu không đúng."); return }
        if idx == 1 {
            guard data.count >= 4 else { fail("Gói dữ liệu đầu thiếu số đếm."); return }
            inCounter = Int(data[2]) | Int(data[3]) << 8
            inParts[idx] = Array(data.dropFirst(4))
        } else { inParts[idx] = Array(data.dropFirst(2)) }
        if inParts.count == inExpected {
            write(miotNotifyUUID, [0, 0, 1, 0])
            let ct = (1...inExpected).flatMap { inParts[$0] ?? [] }
            let counter = inCounter; let def = deferred
            inExpected = 0; inParts = [:]; inCounter = -1; deferred = []
            processFrame(counter: counter, ct: ct)
            for (c, d) in def { processFrame(counter: c, ct: d) }
        }
    }
    private func processFrame(counter: Int, ct: [UInt8]) {
        guard let keys else { return }
        let behind = rxCounter - 1 - counter
        if behind >= 64 || (behind >= 0 && (rxWindow >> UInt64(behind)) & 1 != 0) {
            fail("Dữ liệu nhận bị trùng hoặc quá cũ. Anh kết nối lại."); return
        }
        guard let pt = AesCcm(key: keys.devKey).decrypt(nonce: Miot.nonce(iv: keys.devIv, counter: counter),
                                                        ctAndTag: ct) else {
            fail("Kiểm tra bảo mật dữ liệu thất bại. Anh kết nối lại."); return
        }
        if behind < 0 {
            let shift = counter - rxCounter + 1
            rxWindow = (shift >= 64 ? 0 : rxWindow << UInt64(shift)) | 1
            rxCounter = counter + 1
        } else { rxWindow |= 1 << UInt64(behind) }
        route(pt)
    }
    private func route(_ pt: [UInt8]) {
        guard pt.count >= 2 else { return }
        if let r = active, pt.count >= 4,
           Int(pt[2]) | Int(pt[3]) << 8 == r.seq,
           (r.expectInit ? pt[0] == 0x05 : (pt[1] == 0x20 && pt[0] != 0x0f && pt[0] != 0x0c)) {
            if sendBusy { responseAfterSend = pt } else { finishActive(pt) }
            return
        }
        if pt[0] == 0x0f, pt[1] == 0x20, let values = Miot.parseNotification(pt) { apply(values) }
        else if pt.count >= 5, pt[0] == 0x0c, pt[1] == 0x20, pt[4] == 0x04,
                let values = Miot.parseNotification(pt) { apply(values) }
    }
}

extension BLEManager: CBCentralManagerDelegate {
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        if central.state == .poweredOn, connecting, peripheral == nil { startScan() }
        else if central.state == .unauthorized {
            errorText = "Anh cho phép Bluetooth trong Cài đặt để app kết nối củ sạc."
        } else if central.state == .poweredOff, connecting {
            errorText = "Bluetooth đang tắt, anh bật Bluetooth giúp em."
        }
    }
    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        central.stopScan(); self.peripheral = peripheral; peripheral.delegate = self
        status = "Đang kết nối củ sạc…"
        central.connect(peripheral, options: nil)
    }
    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        connected = true
        peripheral.discoverServices([serviceUUID])
    }
    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        stopPoll()
        if !userClosing && (ready || connecting) {
            errorText = "Củ sạc ngắt kết nối. Anh đóng Xiaomi Home rồi bấm KẾT NỐI lại."
        }
        resetLink(); status = "Chưa kết nối"
    }
    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        fail("Không kết nối được củ sạc. Anh thử lại giúp em.")
    }
}

extension BLEManager: CBPeripheralDelegate {
    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard let service = peripheral.services?.first(where: { $0.uuid == serviceUUID }) else {
            fail("Không tìm được dịch vụ Bluetooth của củ sạc."); return
        }
        peripheral.discoverCharacteristics([upnpUUID, avdtpUUID, miotWriteUUID, miotNotifyUUID, fwUUID],
                                           for: service)
    }
    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        for c in service.characteristics ?? [] { chars[c.uuid] = c }
        guard chars[upnpUUID] != nil, chars[avdtpUUID] != nil,
              chars[miotWriteUUID] != nil, chars[miotNotifyUUID] != nil else {
            fail("Củ sạc thiếu kênh Bluetooth cần thiết."); return
        }
        if let fw = chars[fwUUID] { peripheral.readValue(for: fw) }
        subscribe(avdtpUUID) { [weak self] in self?.stepGreet() }
    }
    func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?) {
        if error == nil {
            subscribed.insert(characteristic.uuid)
            if let then = subscribeThen.removeValue(forKey: characteristic.uuid) {
                waitTimer?.invalidate(); then()
            }
        } else { fail("Không mở được kênh Bluetooth của củ sạc.") }
    }
    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard let data = characteristic.value else { return }
        let bytes = [UInt8](data)
        if characteristic.uuid == fwUUID {
            let text = String(bytes: bytes.prefix { $0 != 0 }, encoding: .ascii)?
                .trimmingCharacters(in: .whitespaces)
            if let text, !text.isEmpty { firmware = text }
            return
        }
        if characteristic.uuid == miotNotifyUUID { handleMiot(bytes); return }
        if characteristic.uuid == upnpUUID, !ready,
           bytes.count == 4, bytes[1] == 0, bytes[2] == 0, bytes[3] == 0,
           (0xe0...0xe3).contains(bytes[0]) || bytes[0] == 0x23 {
            fail(bytes[0] == 0xe0 ? "Củ sạc chưa gắn tài khoản Xiaomi."
                 : "Củ sạc báo đăng nhập thất bại. Mã token sai hoặc củ sạc chưa gắn tài khoản.")
            return
        }
        if waitChan == characteristic.uuid, let match = waitMatch, match(bytes) {
            let then = waitThen; clearWait(); then?(bytes)
        }
    }
}
