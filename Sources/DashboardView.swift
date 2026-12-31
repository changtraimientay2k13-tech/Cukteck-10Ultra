import SwiftUI

struct DashboardView: View {
    @EnvironmentObject private var ble: BLEManager
    @State private var selectedMode = "AI AUTO"
    @State private var timeout = "5 phút"
    @State private var showBluetooth = false
    @State private var showAlert = false
    @State private var alertText = ""

    private let cyan = Color(red: 0.08, green: 0.94, blue: 0.92)
    private let bg = Color(red: 0.012, green: 0.035, blue: 0.052)
    private let modes: [(String, UInt8)] = [("AI AUTO",1),("APPLE FOCUS",2),("MAX PORT (ĐƠN)",3),("BALANCED (ĐÔI)",4)]

    var body: some View {
        ScrollView(.vertical) {
            dashboardContent
                .padding(.horizontal, 13)
                .padding(.top, 7)
                .padding(.bottom, 22)
        }
        .scrollIndicators(.visible)
        .background(bg.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .sheet(isPresented: $showBluetooth) {
            bluetoothSheet
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
        .alert("CUKTECH 10 ULTRA", isPresented: $showAlert) {
            Button("Đóng", role: .cancel) {}
        } message: {
            Text(alertText)
        }
    }

    private var dashboardContent: some View {
        VStack(spacing: 11) {
            header
                .frame(minHeight: 46)
            gauge
                .frame(height: 190)
            ports
                .frame(height: 206)
            modePanel
            chargerPanel
        }
        .frame(maxWidth: .infinity, alignment: .top)
    }

    private var header: some View {
        DashboardHeaderView(
            connectedName: ble.connectedName,
            accent: cyan,
            onBluetoothTap: { showBluetooth = true }
        )
    }

    private var gauge: some View {
        VStack(spacing: 5) {
            ZStack {
                Circle().stroke(cyan.opacity(0.12), lineWidth: 13)
                Circle().trim(from: 0, to: ble.isAuthenticated ? min(max(ble.totalWatts / 120, 0.02), 1) : 0.72)
                    .stroke(AngularGradient(colors: [.cyan, .green, .yellow, .orange, .purple, .cyan], center: .center),
                            style: StrokeStyle(lineWidth: 13, lineCap: .round))
                    .rotationEffect(.degrees(-90)).shadow(color: cyan.opacity(0.55), radius: 8)
                Circle().stroke(.white.opacity(0.05), lineWidth: 1).padding(18)
                VStack(spacing: 5) {
                    Text("TỔNG CÔNG SUẤT").font(.system(size: 9, weight: .bold)).tracking(1.7).foregroundStyle(.white.opacity(0.6))
                    Text(ble.isAuthenticated ? String(format: "%.1f", ble.totalWatts) : "—")
                        .font(.system(size: 43, weight: .black, design: .rounded)).monospacedDigit()
                        .foregroundStyle(cyan).shadow(color: cyan.opacity(0.55), radius: 10)
                    Text("W").font(.system(size: 13, weight: .heavy)).tracking(2).foregroundStyle(.white.opacity(0.75))
                    Text(ble.isAuthenticated ? "DỮ LIỆU TRỰC TIẾP TỪ CUKTECH" : "CHỜ KẾT NỐI DỮ LIỆU MIOT")
                        .font(.system(size: 7, weight: .bold)).tracking(1.1)
                        .foregroundStyle(ble.isAuthenticated ? .green : .orange)
                }
            }.frame(width: 146, height: 146)
            Text(ble.isAuthenticated ? "Bluetooth LE  •  AES-CCM  •  LIVE" : "Bluetooth LE  •  Chưa xác thực dữ liệu")
                .font(.system(size: 8, weight: .medium)).foregroundStyle(.white.opacity(0.45))
        }.frame(maxWidth: .infinity, maxHeight: .infinity).background(panel)
    }

    private var ports: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
            portCard(1, "C1", cyan)
            portCard(2, "C2", Color(red: 0.2, green: 0.7, blue: 1))
            portCard(3, "C3", .purple)
            portCard(4, "A", .orange)
        }
    }

    private func portCard(_ port: Int, _ title: String, _ tint: Color) -> some View {
        let reading = ble.portReadings[port]
        let enabled = (ble.portMask.map { ($0 & UInt32(1 << (port - 1))) != 0 }) ?? false
        return VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text("PORT \(title)").font(.system(size: 10, weight: .black, design: .rounded)).tracking(1).foregroundStyle(tint)
                Spacer()
                Circle().fill(enabled ? .green : .gray.opacity(0.7)).frame(width: 6, height: 6)
                Text(enabled ? "ON" : "STANDBY").font(.system(size: 7, weight: .bold))
                    .foregroundStyle(enabled ? .green : .white.opacity(0.4))
            }
            Text(reading.map { String(format: "%.1f W", $0.watts) } ?? "— W")
                .font(.system(size: 23, weight: .black, design: .rounded)).monospacedDigit()
                .foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.8)
            Text(reading.map { String(format: "%.1f V  •  %.2f A", $0.voltageVolts, $0.currentAmps) } ?? "Chưa có dữ liệu")
                .font(.system(size: 8, weight: .medium)).foregroundStyle(.white.opacity(0.55)).lineLimit(1)
            Button {
                Task {
                    if !(await ble.setPort(port, enabled: !enabled)) {
                        alertText = "Không xác minh được lệnh cho cổng \(title)."
                        showAlert = true
                    }
                }
            } label: {
                Text(enabled ? "TẮT CỔNG" : "BẬT CỔNG").font(.system(size: 8, weight: .black)).tracking(0.7)
                    .foregroundStyle(ble.isAuthenticated ? tint : .white.opacity(0.35))
                    .frame(maxWidth: .infinity).padding(.vertical, 5)
                    .background(tint.opacity(0.1), in: RoundedRectangle(cornerRadius: 6))
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(tint.opacity(0.28)))
            }.buttonStyle(.plain).disabled(!ble.isAuthenticated || ble.portMask == nil)
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(LinearGradient(colors: [tint.opacity(0.1), .white.opacity(0.018)], startPoint: .topLeading, endPoint: .bottomTrailing),
                    in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(tint.opacity(0.42), lineWidth: 1))
        .shadow(color: tint.opacity(0.08), radius: 7)
    }

    private var modePanel: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                sectionTitle("CHẾ ĐỘ SẠC")
                Spacer()
                Text(ble.isAuthenticated ? "ĐIỀU KHIỂN MIOT" : "CHỜ KẾT NỐI")
                    .font(.system(size: 7, weight: .bold)).foregroundStyle(ble.isAuthenticated ? .green : .orange)
            }
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 7), GridItem(.flexible(), spacing: 7)], spacing: 6) {
                ForEach(Array(modes.enumerated()), id: \.offset) { _, mode in
                    Button {
                        Task {
                            if await ble.setScene(mode.1) { selectedMode = mode.0 }
                            else { alertText = "Không xác minh được chế độ trên củ sạc."; showAlert = true }
                        }
                    } label: {
                        Text(mode.0).font(.system(size: 8, weight: .black)).tracking(0.35).lineLimit(1).minimumScaleFactor(0.75)
                            .foregroundStyle(selectedMode == mode.0 ? Color.black : .white.opacity(0.85))
                            .frame(maxWidth: .infinity, minHeight: 29)
                            .background(selectedMode == mode.0 ? cyan : .white.opacity(0.045), in: RoundedRectangle(cornerRadius: 7))
                            .overlay(RoundedRectangle(cornerRadius: 7).stroke(cyan.opacity(0.42)))
                    }.buttonStyle(.plain).disabled(!ble.isAuthenticated)
                }
            }
        }.padding(10).background(panel)
    }

    private var chargerPanel: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack { sectionTitle("MÀN HÌNH CỦ SẠC"); Spacer(); Image(systemName: "display").foregroundStyle(cyan) }
            HStack {
                Text("TỰ TẮT MÀN HÌNH").font(.system(size: 8, weight: .bold)).foregroundStyle(.white.opacity(0.65))
                Spacer()
                Picker("Tự tắt màn hình", selection: $timeout) {
                    ForEach(["1 phút","5 phút","10 phút","30 phút","Luôn bật"], id: \.self) { Text($0).tag($0) }
                }.labelsHidden().pickerStyle(.menu).tint(cyan).font(.system(size: 9, weight: .bold)).disabled(!ble.isAuthenticated)
            }
            Rectangle().fill(.white.opacity(0.08)).frame(height: 1)
            HStack {
                Image(systemName: "thermometer.medium").foregroundStyle(.orange)
                Text("NHIỆT ĐỘ").foregroundStyle(.white.opacity(0.7))
                Spacer()
                Text("Chưa có dữ liệu").foregroundStyle(.white.opacity(0.4))
            }.font(.system(size: 8, weight: .semibold))
            HStack {
                Image(systemName: "wave.3.right").foregroundStyle(cyan)
                Text("TRẠNG THÁI THIẾT BỊ").foregroundStyle(.white.opacity(0.7))
                Spacer()
                Text(ble.isAuthenticated ? "ĐANG HOẠT ĐỘNG" : "CHƯA KẾT NỐI")
                    .foregroundStyle(ble.isAuthenticated ? .green : .orange)
            }.font(.system(size: 8, weight: .bold))
            Spacer(minLength: 0)
            HStack {
                Text("CUKTECH OS HUB  •  VERSION 1.0.0")
                Spacer()
                Text(ble.isAuthenticated ? "ONLINE" : "OFFLINE").foregroundStyle(ble.isAuthenticated ? .green : .orange)
            }.font(.system(size: 7, weight: .bold)).tracking(0.35).foregroundStyle(.white.opacity(0.38))
        }
        .padding(10).background(panel)
        .onChange(of: timeout) { value in
            let map: [String: UInt8] = ["5 phút":1,"10 phút":2,"30 phút":3,"Luôn bật":4,"1 phút":5]
            guard let raw = map[value], ble.isAuthenticated else { return }
            Task {
                if !(await ble.setScreenTimeout(raw)) { alertText = "Không xác minh được thời gian tắt màn hình."; showAlert = true }
            }
        }
    }

    private var bluetoothSheet: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text(ble.status).font(.subheadline.weight(.semibold))
                    Text(ble.protocolStatus).font(.caption).foregroundStyle(ble.isAuthenticated ? .green : .orange)
                    if let name = ble.connectedName {
                        Label(name, systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                        Button("NGẮT KẾT NỐI", role: .destructive) { ble.disconnect() }
                    }
                    if ble.hasSavedDevice {
                        Text("Thiết bị đã lưu · App tự kết nối lại khi mở").font(.caption).foregroundStyle(.green)
                        Button("KẾT NỐI LẠI") { ble.reconnectSaved() }
                    } else {
                        Button(ble.isScanning ? "ĐANG QUÉT…" : "QUÉT THIẾT BỊ CUKTECH") { ble.scan() }.disabled(ble.isScanning)
                    }
                    ForEach(ble.devices) { device in
                        Button {
                            ble.connect(device.id)
                            showBluetooth = false
                        } label: {
                            HStack { Text(device.name); Spacer(); Text("\(device.rssi) dBm").foregroundStyle(.secondary) }
                        }
                    }
                    if !ble.isAuthenticated {
                        Text("Dữ liệu công suất và điều khiển nâng cao cần xác thực MiOT bằng token thiết bị hợp lệ.")
                            .font(.caption2).foregroundStyle(.orange)
                    }
                }.padding()
            }
            .background(bg)
            .navigationTitle("Kết nối Bluetooth")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Đóng") { showBluetooth = false }.foregroundStyle(cyan) } }
        }.preferredColorScheme(.dark)
    }

    private var panel: some View {
        RoundedRectangle(cornerRadius: 15)
            .fill(LinearGradient(colors: [Color(red: 0.025, green: 0.075, blue: 0.09), Color(red: 0.012, green: 0.035, blue: 0.05)],
                                 startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay(RoundedRectangle(cornerRadius: 15).stroke(cyan.opacity(0.22), lineWidth: 1))
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title).font(.system(size: 9, weight: .black, design: .rounded)).tracking(1.25).foregroundStyle(cyan)
    }
}


private struct DashboardHeaderView: View {
    let connectedName: String?
    let accent: Color
    let onBluetoothTap: () -> Void

    var body: some View {
        HStack(spacing: 9) {
            menuControl
            logo
            titles
            Spacer(minLength: 2)
            connectionControl
        }
    }

    private var menuControl: some View {
        Button(action: onBluetoothTap) {
            Image(systemName: "line.3.horizontal")
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(.white.opacity(0.9))
                .frame(width: 30, height: 38)
        }
        .buttonStyle(.plain)
    }

    private var logo: some View {
        ZStack {
            Circle()
                .fill(Color.yellow.opacity(0.13))
                .frame(width: 38, height: 38)
            Image(systemName: "bolt.fill")
                .font(.system(size: 22, weight: .black))
                .foregroundStyle(
                    LinearGradient(
                        colors: [.yellow, accent],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .shadow(color: accent.opacity(0.8), radius: 8)
        }
    }

    private var titles: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("CUKTECH 10 ULTRA")
                .font(.system(size: 15, weight: .black, design: .rounded))
                .tracking(0.35)
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text("POWER CONTROL")
                .font(.system(size: 8, weight: .bold))
                .tracking(2.8)
                .foregroundStyle(accent)
        }
    }

    private var connectionControl: some View {
        Button(action: onBluetoothTap) {
            HStack(spacing: 5) {
                Circle()
                    .fill(connectionTint)
                    .frame(width: 6, height: 6)
                connectionLabel
            }
            .foregroundStyle(connectionTint)
            .padding(.horizontal, 9)
            .padding(.vertical, 8)
            .background(connectionTint.opacity(0.1), in: Capsule())
            .overlay(Capsule().stroke(connectionTint.opacity(0.35)))
        }
        .buttonStyle(.plain)
    }

    private var connectionLabel: some View {
        Group {
            if let name = connectedName {
                Text("Đã kết nối \\(name)")
            } else {
                Text("Chưa kết nối")
            }
        }
        .font(.system(size: 9, weight: .bold))
        .lineLimit(1)
    }

    private var connectionTint: Color {
        connectedName == nil ? .orange : .green
    }
}
