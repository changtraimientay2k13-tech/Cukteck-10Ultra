import SwiftUI

struct DashboardView: View {
    @EnvironmentObject private var ble: BLEManager
    @State private var selectedMode = "AI AUTO"
    @State private var timeout = "5 phút"
    @State private var actionMessage = ""
    @State private var showActionAlert = false
    @State private var selectedTab = 0
    private let cyan = Color(red: 0.08, green: 0.94, blue: 0.92)

    private let modes: [(String, UInt8)] = [
        ("AI AUTO", 1), ("APPLE FOCUS", 2),
        ("MAX PORT (ĐƠN)", 3), ("BALANCED (ĐÔI)", 4)
    ]

    var body: some View {
        GeometryReader { geometry in
            VStack(spacing: 10) {
                header.padding(.top, 4)

                if selectedTab == 0 {
                    gauge
                    LazyVGrid(columns: [.init(.flexible()), .init(.flexible())], spacing: 9) {
                        portCard(1, tint: .green)
                        portCard(2, tint: .cyan)
                        portCard(3, tint: .orange)
                        portCard(4, tint: .pink)
                    }
                    .frame(maxHeight: .infinity)
                } else if selectedTab == 1 {
                    ScrollView {
                        VStack(spacing: 12) {
                            modePanel
                            settingsPanel
                        }
                    }
                    .frame(maxHeight: .infinity)
                } else {
                    ScrollView {
                        bluetoothPanel
                    }
                    .frame(maxHeight: .infinity)
                }

                HStack(spacing: 8) {
                    sectionButton("TỔNG QUAN", icon: "square.grid.2x2.fill", tab: 0)
                    sectionButton("CHẾ ĐỘ", icon: "slider.horizontal.3", tab: 1)
                    sectionButton("KẾT NỐI", icon: "antenna.radiowaves.left.and.right", tab: 2)
                }
                .padding(.top, 2)
            }
            .padding(.horizontal, 14)
            .padding(.top, 6)
            .padding(.bottom, max(geometry.safeAreaInsets.bottom, 8))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Color(red: 0.005, green: 0.025, blue: 0.04).ignoresSafeArea())
        .alert("CUKTECH", isPresented: $showActionAlert) {
            Button("Đóng", role: .cancel) {}
        } message: {
            Text(actionMessage)
        }
    }

    private func sectionButton(_ title: String, icon: String, tab: Int) -> some View {
        Button {
            selectedTab = tab
        } label: {
            VStack(spacing: 4) {
                Image(systemName: icon).font(.system(size: 16, weight: .semibold))
                Text(title).font(.system(size: 9, weight: .bold))
            }
            .foregroundStyle(selectedTab == tab ? cyan : .white.opacity(0.55))
            .frame(maxWidth: .infinity)
            .frame(height: 42)
            .background(selectedTab == tab ? cyan.opacity(0.13) : .white.opacity(0.035),
                        in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10)
                .stroke(selectedTab == tab ? cyan.opacity(0.55) : .white.opacity(0.08)))
        }
        .buttonStyle(.plain)
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: "bolt.circle.fill").font(.system(size: 42)).foregroundStyle(cyan)
            VStack(alignment: .leading, spacing: 3) {
                Text("CUKTECH 10 ULTRA").font(.headline.bold())
                Text("POWER CONTROL").font(.caption2).tracking(3).foregroundStyle(cyan)
            }
            Spacer()
            Image(systemName: ble.isAuthenticated ? "checkmark.circle.fill" : "antenna.radiowaves.left.and.right")
                .foregroundStyle(ble.isAuthenticated ? .green : .orange)
        }.foregroundStyle(.white)
    }

    private var gauge: some View {
        VStack(spacing: 12) {
            ZStack {
                Circle().stroke(cyan.opacity(0.15), lineWidth: 12)
                Circle().trim(from: 0, to: ble.isAuthenticated ? min(ble.totalWatts / 120.0, 1.0) : 0)
                    .stroke(AngularGradient(colors: [.cyan, .green, .purple, .pink], center: .center),
                            style: StrokeStyle(lineWidth: 12, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                VStack(spacing: 8) {
                    Text("TỔNG CÔNG SUẤT").font(.caption).foregroundStyle(.gray)
                    Text(ble.isAuthenticated ? String(format: "%.1f W", ble.totalWatts) : "— W")
                        .font(.system(size: 42, weight: .bold)).foregroundStyle(cyan)
                    Text(ble.isAuthenticated ? "Dữ liệu từ thiết bị" : "Chờ xác thực MiOT")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }.frame(height: 158).padding(8)
            Text(ble.isAuthenticated ? "Đã giải mã AES-CCM · Cập nhật từ BLE" : "Không hiển thị số đo giả")
                .font(.system(size: 10)).foregroundStyle(ble.isAuthenticated ? .green : .orange)
        }.panel()
    }

    private func portCard(_ port: Int, tint: Color) -> some View {
        let reading = ble.portReadings[port]
        let isEnabled = (ble.portMask.map { ($0 & UInt32(1 << (port - 1))) != 0 }) ?? false
        return PortControlCard(
            port: port,
            tint: tint,
            reading: reading,
            isEnabled: isEnabled,
            canControl: ble.isAuthenticated && ble.portMask != nil
        ) { nextValue in
            Task {
                let ok = await ble.setPort(port, enabled: nextValue)
                if !ok {
                    actionMessage = "Không thể xác minh lệnh cho cổng \(port == 4 ? "A" : "C\(port)"). App đã không tự ý thay đổi trạng thái các cổng còn lại."
                    showActionAlert = true
                }
            }
        }
    }

    private var modePanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            heading("CHẾ ĐỘ SẠC")
            LazyVGrid(columns: [.init(.flexible()), .init(.flexible())], spacing: 9) {
                ForEach(0..<modes.count, id: \.self) { index in
                    let option = modes[index]
                    Button {
                        Task {
                            let success = await ble.setScene(option.1)
                            if success { selectedMode = option.0 }
                            else { actionMessage = "Không xác minh được chế độ trên củ sạc."; showActionAlert = true }
                        }
                    } label: {
                        Text(option.0).font(.caption.bold()).frame(maxWidth: .infinity, minHeight: 48)
                            .foregroundStyle(selectedMode == option.0 ? cyan : .white)
                            .background(selectedMode == option.0 ? cyan.opacity(0.14) : .white.opacity(0.04),
                                        in: RoundedRectangle(cornerRadius: 10))
                            .overlay(RoundedRectangle(cornerRadius: 10).stroke(cyan.opacity(0.35)))
                    }.disabled(!ble.isAuthenticated)
                }
            }
            Text(ble.isAuthenticated ? "Chọn chế độ sẽ gửi lệnh và đọc lại để xác minh." : "Cần xác thực MiOT trước khi điều khiển.")
                .font(.caption2).foregroundStyle(.secondary)
        }.panel()
    }

    private var settingsPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            heading("MÀN HÌNH CỦ SẠC")
            Picker("Tự tắt màn hình", selection: $timeout) {
                ForEach(["1 phút", "5 phút", "10 phút", "30 phút", "Luôn bật"], id: \.self) { Text($0) }
            }.tint(cyan).disabled(!ble.isAuthenticated)
            Text("Nhiệt độ: Chưa có thuộc tính nhiệt độ được xác minh")
                .font(.caption).foregroundStyle(.secondary)
        }
        .panel()
        .onChange(of: timeout) { newValue in
            let map: [String: UInt8] = ["5 phút": 1, "10 phút": 2, "30 phút": 3, "Luôn bật": 4, "1 phút": 5]
            guard let value = map[newValue], ble.isAuthenticated else { return }
            Task {
                if !(await ble.setScreenTimeout(value)) {
                    actionMessage = "Không xác minh được thời gian tắt màn hình."
                    showActionAlert = true
                }
            }
        }
    }

    private var bluetoothPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            heading("BLUETOOTH LE")
            Text(ble.status).font(.subheadline)
            Text(ble.protocolStatus).font(.caption).foregroundStyle(ble.isAuthenticated ? .green : .orange)
            if let name = ble.connectedName {
                Text("Thiết bị: \(name)").font(.caption).foregroundStyle(.green)
                if !ble.firmwareVersion.isEmpty && ble.firmwareVersion != "Chưa đọc" {
                    Text("Firmware: \(ble.firmwareVersion)").font(.caption2).foregroundStyle(.secondary)
                }
                Button("NGẮT KẾT NỐI", action: ble.disconnect)
                    .font(.caption.bold()).foregroundStyle(.orange)
            }
            if ble.hasSavedDevice {
                Text("Thiết bị đã lưu · App sẽ tự kết nối khi mở lại")
                    .font(.caption2).foregroundStyle(.green)
            }
            if !ble.isAuthenticated {
                Text("Không cần nhập Token để kết nối. Số đo công suất và điều khiển cổng sẽ mở khi có xác thực MiOT.")
                    .font(.caption2).foregroundStyle(.orange)
            }
            Button {
                if ble.hasSavedDevice { ble.reconnectSaved() } else { ble.scan() }
            } label: {
                Label(ble.isScanning ? "ĐANG QUÉT…" : (ble.hasSavedDevice ? "KẾT NỐI LẠI" : "QUÉT THIẾT BỊ"),
                      systemImage: ble.hasSavedDevice ? "arrow.clockwise" : "magnifyingglass")
                    .frame(maxWidth: .infinity).padding(12)
                    .background(cyan.opacity(0.15), in: RoundedRectangle(cornerRadius: 10))
            }.disabled(ble.isScanning || ble.connectedName != nil)
            if !ble.discovered.isEmpty {
                Divider().overlay(.cyan.opacity(0.3))
                Text("DỊCH VỤ / ĐẶC TÍNH BLE").font(.caption.bold()).foregroundStyle(cyan)
                ForEach(ble.discovered) { item in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(item.id).font(.system(.caption2, design: .monospaced))
                        Text("Service: \(item.service) · \(item.properties)")
                            .font(.caption2).foregroundStyle(.secondary)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
                Text("GÓI BLE · \(ble.packetCount) lần cập nhật")
                    .font(.caption.bold()).foregroundStyle(cyan)
                Text(ble.latestPacket).font(.system(.caption2, design: .monospaced))
                    .textSelection(.enabled).foregroundStyle(.white)
            }
            ForEach(ble.devices) { device in
                Button { ble.connect(device.id) } label: {
                    HStack {
                        Text(device.name)
                        Spacer()
                        Text("\(device.rssi) dBm").foregroundStyle(.secondary)
                    }.font(.caption).padding(8)
                }.buttonStyle(.plain)
            }
        }.panel()
    }

    private func heading(_ text: String) -> some View {
        Text(text).font(.subheadline.bold()).foregroundStyle(cyan)
    }
}

private struct PortControlCard: View {
    let port: Int
    let tint: Color
    let reading: CuktechPortReading?
    let isEnabled: Bool
    let canControl: Bool
    let onToggle: (Bool) -> Void

    private var title: String { port == 4 ? "A" : "C\(port)" }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(title).font(.headline.bold())
                Spacer()
                Circle().fill(isEnabled ? .green : .gray).frame(width: 8, height: 8)
            }
            Text(reading.map { String(format: "%.1f W", $0.watts) } ?? "— W")
                .font(.system(size: 23, weight: .bold))
            if let reading {
                Text(String(format: "%.1f V · %.1f A", reading.voltageVolts, reading.currentAmps))
                    .font(.caption2)
            } else {
                Text("Chưa có dữ liệu").font(.caption)
            }
            Button(isEnabled ? "TẮT CỔNG" : "BẬT CỔNG") {
                onToggle(!isEnabled)
            }
            .font(.caption.bold())
            .frame(maxWidth: .infinity)
            .padding(.vertical, 5)
            .foregroundStyle(canControl ? tint : .gray)
            .background(tint.opacity(canControl ? 0.12 : 0.04), in: RoundedRectangle(cornerRadius: 8))
            .disabled(!canControl)
        }
        .foregroundStyle(tint)
        .frame(maxWidth: .infinity, minHeight: 108, alignment: .leading)
        .padding(13)
        .background(tint.opacity(0.09), in: RoundedRectangle(cornerRadius: 15))
        .overlay(RoundedRectangle(cornerRadius: 15).stroke(tint.opacity(0.7)))
    }
}

extension View {
    func panel() -> some View {
        padding(13).background(.white.opacity(0.035), in: RoundedRectangle(cornerRadius: 17))
            .overlay(RoundedRectangle(cornerRadius: 17).stroke(.cyan.opacity(0.25)))
    }
}
