import SwiftUI

struct ContentView: View {
    @StateObject private var ble = BLEManager()
    @State private var tokenInput = Keychain.loadToken() ?? ""
    @State private var showToken = false
    @State private var timerPort: Int?
    @State private var trickleHours = "2"
    @State private var trickleMinutes = "0"

    private let portNames = ["C1", "C2", "C3", "A"]
    private let portColors: [Color] = [.green, .blue, .orange, .purple]
    private let modeNames = ["Tự động", "Ưu tiên Apple", "Ưu tiên 1 cổng", "Cân bằng"]
    private let modeDescriptions = ["Tự chia công suất, dùng hằng ngày.", "Hợp iPhone, iPad, Mac.",
                                    "Sạc nhanh 1 máy hoặc laptop.", "Chia đều, sạc nhiều máy."]

    private func fmt(_ v: Double) -> String {
        String(format: "%.1f", v).replacingOccurrences(of: ".", with: ",")
    }
    private var charging: [Bool] {
        ble.ports.map { $0.inUse && $0.current >= 0.05 && $0.power >= 0.1 }
    }
    private var totalPower: Double {
        zip(ble.ports, charging).reduce(0) { $0 + ($1.1 ? $1.0.power : 0) }
    }
    private var portMask: Int { Int(ble.props[Piid.portCtl] ?? 0x0f) }
    private var trickleOn: Bool {
        (ble.props[Piid.usbAAlwaysOn] ?? 0) != 0 && (ble.props[Piid.countdownC1 + 3] ?? 0) > 0
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 10) {
                header
                if let error = ble.errorText {
                    Text(error).font(.footnote).foregroundColor(.white)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10).background(Color.red.opacity(0.85))
                        .cornerRadius(12)
                }
                if tokenInput.isEmpty || showToken { tokenPanel }
                totalPanel
                portsGrid
                modesPanel
                displayPanel
                footer
            }
            .padding(12)
        }
        .background(Color(red: 0.03, green: 0.07, blue: 0.16).ignoresSafeArea())
        .sheet(item: Binding(get: { timerPort.map { TimerPort(id: $0) } },
                             set: { timerPort = $0?.id })) { item in
            timerSheet(item.id)
        }
    }

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Image(systemName: "bolt.fill").foregroundColor(.yellow)
                    Text("TRI BUI CUKTECH 10").font(.headline).foregroundColor(.white)
                }
                Link("Hỗ trợ liên hệ: 0977.06.46.47",
                     destination: URL(string: "tel:0977064647")!)
                    .font(.footnote).foregroundColor(.cyan)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 1) {
                Button(ble.ready || ble.connecting ? "KẾT NỐI" : "KẾT NỐI") {
                    if ble.ready || ble.connecting { ble.disconnect() }
                    else { ble.connect(tokenHex: tokenInput) }
                }
                .font(.headline)
                .foregroundColor(.orange)
                .opacity(ble.ready ? 1 : 0.55)
                Text(ble.ready ? "Đã kết nối" : (ble.connecting ? "Đang kết nối…" : "Chưa kết nối"))
                    .font(.caption)
                    .foregroundColor(ble.ready ? .green : .orange.opacity(0.7))
            }
        }
    }

    private var tokenPanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Mã token củ sạc").font(.subheadline).bold().foregroundColor(.white)
            Text("Dán mã token 24 ký tự hex của củ sạc. Mã chỉ lưu trong Keychain trên iPhone này. Đóng Xiaomi Home trước khi kết nối, củ sạc chỉ nhận một kết nối Bluetooth.")
                .font(.footnote).foregroundColor(.white.opacity(0.8))
            TextField("Mã token", text: $tokenInput)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
                .padding(10).background(Color.white.opacity(0.12)).cornerRadius(10)
                .foregroundColor(.white)
            HStack {
                Button("Lưu mã token") {
                    Keychain.saveToken(tokenInput.trimmingCharacters(in: .whitespaces))
                    showToken = false
                }.buttonStyle(.borderedProminent)
                if !tokenInput.isEmpty {
                    Button("Xoá mã") { Keychain.deleteToken(); tokenInput = "" }
                        .foregroundColor(.red)
                }
            }
        }
        .padding(12).background(Color.white.opacity(0.07)).cornerRadius(16)
    }

    private var totalPanel: some View {
        VStack(spacing: 2) {
            Text("TỔNG CÔNG SUẤT").font(.caption).bold().foregroundColor(.white.opacity(0.85))
            Text("\(fmt(totalPower)) W").font(.system(size: 40, weight: .bold)).foregroundColor(.white)
            Text("\(charging.filter { $0 }.count)/4 cổng đang sạc" +
                 (ble.props[Piid.sceneMode].map { " · " + modeNames[max(0, min(3, Int($0) - 1))] } ?? ""))
                .font(.footnote).foregroundColor(.white)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 10)
        .background(LinearGradient(colors: [.teal, .blue, .purple, .pink],
                                   startPoint: .leading, endPoint: .trailing))
        .cornerRadius(18)
    }

    private var portsGrid: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
            ForEach(0..<4, id: \.self) { i in portCard(i) }
        }
    }

    private func portCard(_ i: Int) -> some View {
        let sample = ble.ports[i]
        let isCharging = charging[i]
        let isOn = portMask & (1 << i) != 0
        let trickle = i == 3 && trickleOn && isCharging
        let protocolLabel = ble.props[i < 2 ? 0x11 : 0x12].flatMap { PortProtocol.label(port: i, word: $0) }
        let status = !isOn ? "Đã tắt" : trickle ? "Sạc nhỏ giọt"
            : isCharging ? "Đang sạc" + (protocolLabel.map { " · " + $0 } ?? "") : "Chưa cắm"
        return VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text("Cổng \(portNames[i])").font(.subheadline).bold().foregroundColor(portColors[i])
                Spacer()
                Toggle("", isOn: Binding(get: { isOn }, set: { on in togglePort(i, on: on) }))
                    .labelsHidden().tint(portColors[i]).disabled(!ble.ready)
            }
            Text("\(fmt(isCharging ? sample.power : 0)) W")
                .font(.system(size: 26, weight: .bold)).foregroundColor(portColors[i])
            Text(isCharging ? "\(fmt(sample.voltage)) V · \(fmt(sample.current)) A" : "— V · — A")
                .font(.footnote).foregroundColor(.white.opacity(0.85))
            HStack {
                Text(status).font(.caption).foregroundColor(.white)
                Spacer()
                Text("⏱ Hẹn giờ").font(.caption).foregroundColor(.cyan)
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .background(portColors[i].opacity(0.14))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(portColors[i].opacity(0.75), lineWidth: 1.5))
        .cornerRadius(16)
        .onTapGesture { timerPort = i; ble.readCountdowns() }
    }

    private func togglePort(_ i: Int, on: Bool) {
        var mask = portMask
        if on { mask |= 1 << i } else { mask &= ~(1 << i) }
        ble.setProp({ Miot.encodeSetU8(seq: $0, piid: Piid.portCtl, mask) },
                    piid: Piid.portCtl, optimistic: UInt32(mask))
    }

    private var modesPanel: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Chế độ sạc").font(.subheadline).bold().foregroundColor(.white)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
                ForEach(0..<4, id: \.self) { i in
                    let active = Int(ble.props[Piid.sceneMode] ?? 0) == i + 1
                    Button {
                        ble.setProp({ Miot.encodeSetU8(seq: $0, piid: Piid.sceneMode, i + 1) },
                                    piid: Piid.sceneMode, optimistic: UInt32(i + 1))
                    } label: {
                        VStack(alignment: .leading, spacing: 1) {
                            HStack {
                                Text(modeNames[i]).font(.footnote).bold().foregroundColor(portColors[i])
                                Spacer()
                                if active { Text("✓").foregroundColor(portColors[i]) }
                            }
                            Text(modeDescriptions[i]).font(.caption2)
                                .foregroundColor(.white.opacity(0.8))
                                .lineLimit(2, reservesSpace: true)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(.horizontal, 8).padding(.vertical, 5)
                        .frame(maxWidth: .infinity, minHeight: 54, alignment: .topLeading)
                        .background(portColors[i].opacity(active ? 0.30 : 0.08))
                        .overlay(RoundedRectangle(cornerRadius: 12)
                            .stroke(portColors[i].opacity(active ? 1 : 0.4), lineWidth: active ? 2 : 1))
                        .cornerRadius(12)
                    }
                    .disabled(!ble.ready)
                }
            }
        }
        .padding(10).background(Color.white.opacity(0.07)).cornerRadius(16)
    }

    private var displayPanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Màn hình củ sạc").font(.subheadline).bold().foregroundColor(.white)
            HStack(spacing: 6) {
                Text("Tắt sau").font(.footnote).foregroundColor(.white.opacity(0.85))
                ForEach([(5, "1 phút"), (1, "5 phút"), (2, "10 phút"), (3, "30 phút"), (4, "Luôn bật")],
                        id: \.0) { option in
                    Button(option.1) {
                        ble.setProp({ Miot.encodeSetU8(seq: $0, piid: Piid.screenSaveTime, option.0) },
                                    piid: Piid.screenSaveTime, optimistic: UInt32(option.0))
                    }
                    .font(.caption2).padding(.horizontal, 7).padding(.vertical, 5)
                    .background((ble.props[Piid.screenSaveTime].map(Int.init) ?? -1) == option.0
                                ? Color.cyan.opacity(0.5) : Color.white.opacity(0.12))
                    .foregroundColor(.white).cornerRadius(20).disabled(!ble.ready)
                }
            }
            HStack {
                Toggle("Tắt khi rảnh", isOn: Binding(
                    get: { (ble.props[Piid.screenOffIdle] ?? 0) != 0 },
                    set: { v in ble.setProp({ Miot.encodeSetBool(seq: $0, piid: Piid.screenOffIdle, v) },
                                            piid: Piid.screenOffIdle, optimistic: v ? 1 : 0) }))
                    .font(.footnote).foregroundColor(.white).disabled(!ble.ready)
                Toggle("Khoá xoay", isOn: Binding(
                    get: { (ble.props[Piid.screenDirLock] ?? 0) != 0 },
                    set: { v in ble.setProp({ Miot.encodeSetBool(seq: $0, piid: Piid.screenDirLock, v) },
                                            piid: Piid.screenDirLock, optimistic: v ? 1 : 0) }))
                    .font(.footnote).foregroundColor(.white).disabled(!ble.ready)
            }
            Divider().background(Color.white.opacity(0.3))
            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Sạc nhỏ giọt cổng A").font(.footnote).bold().foregroundColor(.purple)
                    Text("Giữ cổng A bật cho thiết bị nhỏ, hết giờ tự tắt.")
                        .font(.caption2).foregroundColor(.white.opacity(0.75))
                }
                Spacer()
                Toggle("", isOn: Binding(get: { trickleOn }, set: { setTrickle($0) }))
                    .labelsHidden().tint(.purple).disabled(!ble.ready)
            }
            HStack(spacing: 8) {
                TextField("Giờ", text: $trickleHours).keyboardType(.numberPad)
                    .padding(9).background(Color.white.opacity(0.12)).cornerRadius(10).foregroundColor(.white)
                TextField("Phút", text: $trickleMinutes).keyboardType(.numberPad)
                    .padding(9).background(Color.white.opacity(0.12)).cornerRadius(10).foregroundColor(.white)
            }
        }
        .padding(10).background(Color.white.opacity(0.07)).cornerRadius(16)
    }

    private func setTrickle(_ on: Bool) {
        let total = (Int(trickleHours) ?? 0) * 60 + (Int(trickleMinutes) ?? 0)
        let minutes = on ? max(1, min(1440, total == 0 ? 120 : total)) : 0
        ble.setProp({ Miot.encodeSetBool(seq: $0, piid: Piid.usbAAlwaysOn, on) },
                    piid: Piid.usbAAlwaysOn, optimistic: on ? 1 : 0) { _ in
            ble.setProp({ Miot.encodeSetU16(seq: $0, piid: Piid.countdownC1 + 3, minutes) },
                        piid: Piid.countdownC1 + 3, optimistic: UInt32(minutes))
        }
    }

    private var footer: some View {
        HStack {
            Text("Phiên bản 1.0" + (ble.firmware.map { " · củ sạc \($0)" } ?? ""))
                .font(.footnote).foregroundColor(.white.opacity(0.85))
            Spacer()
            Button("Đăng xuất") {
                ble.disconnect(); Keychain.deleteToken(); tokenInput = ""; showToken = true
            }.font(.footnote).foregroundColor(.cyan)
        }
        .padding(.horizontal, 4)
    }

    private func timerSheet(_ i: Int) -> some View {
        TimerSheet(portName: portNames[i], color: portColors[i],
                   timer: ble.props[Piid.countdownC1 + i].map { Int($0) },
                   keepAOn: i == 3 ? (ble.props[Piid.usbAAlwaysOn] ?? 0) != 0 : nil,
                   ready: ble.ready,
                   apply: { minutes in
                       ble.setProp({ Miot.encodeSetU16(seq: $0, piid: Piid.countdownC1 + i, minutes) },
                                   piid: Piid.countdownC1 + i, optimistic: UInt32(minutes))
                   },
                   keepA: { on in
                       ble.setProp({ Miot.encodeSetBool(seq: $0, piid: Piid.usbAAlwaysOn, on) },
                                   piid: Piid.usbAAlwaysOn, optimistic: on ? 1 : 0)
                   })
    }
}

private struct TimerPort: Identifiable { let id: Int }

private struct TimerSheet: View {
    let portName: String; let color: Color; let timer: Int?
    let keepAOn: Bool?; let ready: Bool
    let apply: (Int) -> Void; let keepA: (Bool) -> Void
    @State private var minutes = "60"
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if let timer, timer > 0 {
                        Text("Cổng \(portName) sẽ tắt sau \(timer) phút.")
                    } else {
                        Text("Cổng \(portName) chưa hẹn giờ. Hết giờ cổng tự tắt.")
                    }
                    HStack {
                        ForEach([30, 60, 120, 240], id: \.self) { m in
                            Button(m < 60 ? "\(m) phút" : "\(m / 60) giờ") { minutes = "\(m)" }
                                .buttonStyle(.bordered)
                        }
                    }
                    TextField("Phút", text: $minutes).keyboardType(.numberPad)
                    if let timer, timer > 0 {
                        Button("Huỷ hẹn giờ", role: .destructive) { apply(0); dismiss() }
                    }
                }
                if let keepAOn {
                    Section {
                        Toggle("Giữ cổng A luôn bật", isOn: Binding(get: { keepAOn }, set: { keepA($0) }))
                    }
                }
            }
            .navigationTitle("Hẹn giờ tắt cổng \(portName)")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Quay lại") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Áp dụng hẹn giờ") {
                        if let m = Int(minutes), (1...65535).contains(m) { apply(m) }
                        dismiss()
                    }.disabled(!ready)
                }
            }
        }
    }
}
