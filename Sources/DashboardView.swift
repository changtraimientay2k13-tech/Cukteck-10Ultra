import SwiftUI

struct DashboardView: View {
    @EnvironmentObject private var ble: BLEManager
    @State private var selectedMode = "AI AUTO"
    @State private var timeout = "5 phút"
    private let cyan = Color(red: 0.08, green: 0.94, blue: 0.92)

    var body: some View {
        ZStack {
            Color(red: 0.005, green: 0.025, blue: 0.04).ignoresSafeArea()
            ScrollView {
                VStack(spacing: 16) {
                    header
                    gauge
                    LazyVGrid(columns: [.init(.flexible()), .init(.flexible())], spacing: 12) {
                        PortCard(name: "C1", tint: .green)
                        PortCard(name: "C2", tint: .cyan)
                        PortCard(name: "C3", tint: .orange)
                        PortCard(name: "A", tint: .pink)
                    }
                    modes
                    settings
                    bluetoothPanel
                    Text("CUKTECH OS HUB · iOS").font(.caption2).foregroundStyle(.gray)
                }.padding(14)
            }
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: "bolt.circle.fill").font(.system(size: 42)).foregroundStyle(cyan)
            VStack(alignment: .leading, spacing: 3) {
                Text("CUKTECH 10 ULTRA").font(.headline.bold())
                Text("POWER CONTROL").font(.caption2).tracking(3).foregroundStyle(cyan)
            }
            Spacer()
            Image(systemName: "antenna.radiowaves.left.and.right").foregroundStyle(.green)
        }.foregroundStyle(.white)
    }

    private var gauge: some View {
        VStack(spacing: 12) {
            ZStack {
                Circle().stroke(cyan.opacity(0.15), lineWidth: 12)
                Circle().trim(from: 0, to: 0.72)
                    .stroke(AngularGradient(colors: [.cyan, .green, .purple, .pink], center: .center),
                            style: StrokeStyle(lineWidth: 12, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                VStack(spacing: 8) {
                    Text("TỔNG CÔNG SUẤT").font(.caption).foregroundStyle(.gray)
                    Text("— W").font(.system(size: 42, weight: .bold)).foregroundStyle(cyan)
                    Text("Chờ dữ liệu thiết bị").font(.caption).foregroundStyle(.secondary)
                }
            }.frame(height: 245).padding(14)
            Text("Dữ liệu chưa xác thực · Không phải số đo thật")
                .font(.caption2).foregroundStyle(.orange)
        }.panel()
    }

    private var modes: some View {
        VStack(alignment: .leading, spacing: 10) {
            heading("CHẾ ĐỘ SẠC")
            let options = ["AI AUTO", "APPLE FOCUS", "MAX PORT (ĐƠN)", "BALANCED (ĐÔI)"]
            LazyVGrid(columns: [.init(.flexible()), .init(.flexible())], spacing: 9) {
                ForEach(options, id: \.self) { option in
                    Button { selectedMode = option } label: {
                        Text(option).font(.caption.bold()).frame(maxWidth: .infinity, minHeight: 48)
                            .foregroundStyle(selectedMode == option ? cyan : .white)
                            .background(selectedMode == option ? cyan.opacity(0.14) : .white.opacity(0.04),
                                        in: RoundedRectangle(cornerRadius: 10))
                            .overlay(RoundedRectangle(cornerRadius: 10).stroke(cyan.opacity(0.35)))
                    }
                }
            }
            Text("Điều khiển sẽ khóa cho đến khi xác minh giao thức thiết bị.")
                .font(.caption2).foregroundStyle(.secondary)
        }.panel()
    }

    private var settings: some View {
        VStack(alignment: .leading, spacing: 10) {
            heading("MÀN HÌNH CỦ SẠC")
            Picker("Tự tắt màn hình", selection: $timeout) {
                ForEach(["1 phút", "5 phút", "10 phút", "30 phút", "Luôn bật"], id: \.self) { Text($0) }
            }.tint(cyan)
            Text("Nhiệt độ: Chưa có dữ liệu").font(.caption).foregroundStyle(.secondary)
        }.panel()
    }

    private var bluetoothPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            heading("BLUETOOTH LE")
            Text(ble.status).font(.subheadline)
            if let name = ble.connectedName {
                Text("Thiết bị: \(name)").font(.caption).foregroundStyle(.green)
                Button("NGẮT KẾT NỐI", action: ble.disconnect)
                    .font(.caption.bold()).foregroundStyle(.orange)
            }
            if ble.hasSavedDevice {
                Text("Thiết bị đã lưu · App sẽ tự kết nối khi mở lại")
                    .font(.caption2).foregroundStyle(.green)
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
                Text("GÓI BLE THÔ · \(ble.packetCount) lần cập nhật")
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

struct PortCard: View {
    let name: String
    let tint: Color
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(name).font(.headline.bold())
            Text("— W").font(.system(size: 27, weight: .bold))
            Text("Chờ dữ liệu").font(.caption)
        }.foregroundStyle(tint).frame(maxWidth: .infinity, minHeight: 105, alignment: .leading)
            .padding(13).background(tint.opacity(0.09), in: RoundedRectangle(cornerRadius: 15))
            .overlay(RoundedRectangle(cornerRadius: 15).stroke(tint.opacity(0.7)))
    }
}

extension View {
    func panel() -> some View {
        padding(13).background(.white.opacity(0.035), in: RoundedRectangle(cornerRadius: 17))
            .overlay(RoundedRectangle(cornerRadius: 17).stroke(.cyan.opacity(0.25)))
    }
}
