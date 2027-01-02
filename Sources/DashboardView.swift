import SwiftUI
import UIKit

// MARK: - Bảng màu neon

private enum Neon {
    static let background = Color(red: 0.010, green: 0.020, blue: 0.045)
    static let panelTop = Color(red: 0.030, green: 0.075, blue: 0.120)
    static let panelBottom = Color(red: 0.012, green: 0.030, blue: 0.055)
    static let cyan = Color(red: 0.20, green: 0.90, blue: 1.00)
    static let green = Color(red: 0.24, green: 0.98, blue: 0.50)
    static let amber = Color(red: 1.00, green: 0.66, blue: 0.16)
    static let magenta = Color(red: 0.98, green: 0.30, blue: 0.98)
    static let ink = Color(red: 0.02, green: 0.10, blue: 0.14)
}

private func portTint(_ port: Int) -> Color {
    switch port {
    case 1: return Neon.green
    case 2: return Neon.cyan
    case 3: return Neon.amber
    default: return Neon.magenta
    }
}

private func portLabel(_ port: Int) -> String {
    port == 4 ? "A" : "C\(port)"
}

private struct ChargeMode: Identifiable {
    let id: UInt8
    let title: String
    let subtitle: String
    let symbol: String
    let tint: Color
}

private struct TimeoutOption: Identifiable {
    let id: UInt8
    let label: String
}

// MARK: - Màn hình chính

struct DashboardView: View {
    @EnvironmentObject private var ble: BLEManager
    @StateObject private var xiaomi = XiaomiCloudClient()
    @State private var selectedScene: UInt8 = 1
    @State private var screenTimeout: UInt8 = 1
    @State private var showBluetooth = false
    @State private var timerPort: Int?
    @State private var tokenInput = ""
    @State private var showXiaomiLogin = false
    @State private var showAlert = false
    @State private var alertText = ""
    @State private var showOvernight = false
    @State private var boost = false
    @State private var wattHistory: [Int: [Double]] = [:]

    private let modes: [ChargeMode] = [
        ChargeMode(id: 1, title: "AI AUTO", subtitle: "Tự động chia dòng", symbol: "memorychip", tint: Neon.green),
        ChargeMode(id: 2, title: "APPLE FOCUS", subtitle: "Ưu tiên Apple (iPhone, iPad, Mac)", symbol: "apple.logo", tint: Neon.cyan),
        ChargeMode(id: 3, title: "MAX PORT (ĐƠN)", subtitle: "Dồn 140W cho 1 cổng", symbol: "bolt.horizontal.fill", tint: Neon.amber),
        ChargeMode(id: 4, title: "BALANCED (ĐÔI)", subtitle: "Cân bằng đa thiết bị", symbol: "scalemass.fill", tint: Neon.magenta)
    ]
    private let timeouts: [TimeoutOption] = [
        TimeoutOption(id: 5, label: "1 phút"),
        TimeoutOption(id: 1, label: "5 phút"),
        TimeoutOption(id: 2, label: "10 phút"),
        TimeoutOption(id: 3, label: "30 phút"),
        TimeoutOption(id: 4, label: "Luôn bật")
    ]

    // Khung thiết kế cố định, thu phóng vừa màn hình iPhone, không cần cuộn.
    private let designWidth: CGFloat = 393
    private let designHeight: CGFloat = 760
    private let routeHeight: CGFloat = 24
    private let cardHeight: CGFloat = 104
    private let rowSpacing: CGFloat = 8
    private let columnSpacing: CGFloat = 58

    var body: some View {
        GeometryReader { geometry in
            let scale = min(geometry.size.width / designWidth, geometry.size.height / designHeight)
            ZStack {
                canvas
                    .frame(width: designWidth, height: designHeight)
                    .scaleEffect(scale)
                    .frame(width: geometry.size.width, height: geometry.size.height)
            }
            .sheet(item: timerBinding) { target in
                PortTimerSheet(port: target.id, tint: portTint(target.id),
                               current: Int(ble.portCountdowns[target.id] ?? 0),
                               live: ble.isAuthenticated,
                               apply: { minutes in
                                   await ble.setPortCountdown(target.id, minutes: minutes)
                               })
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
            }
        }
        .background(background.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .sheet(isPresented: $showBluetooth) {
            bluetoothSheet
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showOvernight) {
            OvernightSheet()
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
        .alert("CUKTECH 10 ULTRA", isPresented: $showAlert) {
            Button("Đóng", role: .cancel) {}
        } message: {
            Text(alertText)
        }
        .onChange(of: ble.selectedScene) { value in
            if let value {
                selectedScene = value
                boost = value == 3
            }
        }
        .onChange(of: ble.screenTimeout) { value in
            if let value { screenTimeout = value }
        }
        .onChange(of: ble.portReadings) { readings in
            updateHistory(readings)
        }
    }

    private var timerBinding: Binding<TimerTarget?> {
        Binding(get: { timerPort.map { TimerTarget(id: $0) } },
                set: { timerPort = $0?.id })
    }

    private var canvas: some View {
        VStack(spacing: 0) {
            header
                .frame(height: 38)
            Spacer(minLength: 2)
            powerSection
                .frame(height: 192)
            Spacer(minLength: 2)
            portsSection
            Spacer(minLength: 4)
            modesPanel
            Spacer(minLength: 4)
            screenPanel
            Spacer(minLength: 3)
            footer
                .frame(height: 14)
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 4)
        .frame(width: designWidth, height: designHeight, alignment: .top)
    }

    // MARK: Nền

    private var background: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.022, green: 0.055, blue: 0.105), Neon.background,
                                    Color(red: 0.008, green: 0.018, blue: 0.040)],
                           startPoint: .top, endPoint: .bottom)
            RadialGradient(colors: [Neon.cyan.opacity(0.12), .clear], center: .top,
                           startRadius: 16, endRadius: 340)
        }
    }

    // MARK: Thanh tiêu đề

    private var header: some View {
        HStack(spacing: 8) {
            Button { showBluetooth = true } label: {
                Image(systemName: "line.3.horizontal")
                    .font(.system(size: 19, weight: .bold))
                    .foregroundStyle(Neon.cyan)
                    .shadow(color: Neon.cyan.opacity(0.85), radius: 5)
                    .frame(width: 26, height: 34)
            }
            .buttonStyle(.plain)

            logoBadge

            VStack(alignment: .leading, spacing: 1) {
                Text("CUKTECH 10 ULTRA")
                    .font(.system(size: 13.5, weight: .black, design: .rounded))
                    .tracking(0.3)
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Link(destination: URL(string: "https://zalo.me/84979004317")!) {
                    HStack(spacing: 3) {
                        Text("POWER CONTROL")
                            .foregroundStyle(.white.opacity(0.55))
                        Text("· ZALO")
                            .foregroundStyle(Neon.cyan.opacity(0.95))
                            .shadow(color: Neon.cyan.opacity(0.55), radius: 3)
                    }
                    .font(.system(size: 7, weight: .semibold))
                    .tracking(2.4)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                }
                .buttonStyle(.plain)
            }

            Spacer(minLength: 2)

            connectionBadge
        }
    }

    private var logoBadge: some View {
        ZStack {
            Circle()
                .fill(RadialGradient(colors: [Neon.cyan.opacity(0.28), Color.black.opacity(0.9)],
                                     center: .center, startRadius: 2, endRadius: 19))
            Circle()
                .stroke(AngularGradient(colors: [Neon.cyan, .white.opacity(0.9), Neon.green, Neon.cyan],
                                        center: .center), lineWidth: 1.5)
            Image(systemName: "bolt.fill")
                .font(.system(size: 16, weight: .black))
                .foregroundStyle(LinearGradient(colors: [Color(red: 1.0, green: 0.95, blue: 0.45), Neon.cyan],
                                                startPoint: .top, endPoint: .bottom))
                .shadow(color: Neon.cyan.opacity(0.9), radius: 5)
        }
        .frame(width: 30, height: 30)
    }

    private var connectionBadge: some View {
        let connected = ble.connectedName != nil
        let tint = connected ? Neon.green : Neon.amber
        return Button { showBluetooth = true } label: {
            HStack(spacing: 5) {
                Image(systemName: "bluetooth")
                    .font(.system(size: 11, weight: .bold))
                VStack(alignment: .leading, spacing: 1) {
                    Text(connected ? "Đã kết nối" : "Chưa kết nối")
                        .font(.system(size: 9, weight: .bold))
                        .lineLimit(1)
                    HStack(spacing: 3) {
                        Text(ble.connectedName ?? "AD1204U")
                            .font(.system(size: 7, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.8))
                            .lineLimit(1)
                        Circle()
                            .fill(tint)
                            .frame(width: 4.5, height: 4.5)
                            .shadow(color: tint, radius: 3)
                    }
                }
            }
            .foregroundStyle(tint)
            .padding(.horizontal, 7)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 8)
                    .fill(LinearGradient(colors: [tint.opacity(0.20), tint.opacity(0.05)],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
            )
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(tint.opacity(0.75), lineWidth: 1))
            .shadow(color: tint.opacity(0.30), radius: 7)
            .frame(maxWidth: 112, alignment: .trailing)
        }
        .buttonStyle(.plain)
    }

    // MARK: Đồng hồ công suất

    private var powerSection: some View {
        ZStack {
            GaugeRingsView(ratio: gaugeRatio, spinning: isGaugeSpinning)
            VStack(spacing: 0) {
                Text("TỔNG CÔNG SUẤT")
                    .font(.system(size: 7.5, weight: .bold))
                    .tracking(1.7)
                    .foregroundStyle(.white.opacity(0.78))
                HStack(alignment: .firstTextBaseline, spacing: 2) {
                    Text(totalText)
                        .font(.system(size: 38, weight: .black, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(Neon.cyan)
                        .shadow(color: Neon.cyan.opacity(0.75), radius: 10)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                    Text("W")
                        .font(.system(size: 17, weight: .heavy, design: .rounded))
                        .foregroundStyle(Neon.cyan.opacity(0.95))
                        .shadow(color: Neon.cyan.opacity(0.6), radius: 7)
                }
                LiveWaveform(active: ble.isAuthenticated && ble.totalWatts > 0.1, tint: Neon.cyan)
                    .frame(width: 100, height: 24)
                    .padding(.top, -4)
                Text("Điện áp trung bình")
                    .font(.system(size: 8, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.62))
                    .padding(.top, 1)
                HStack(spacing: 5) {
                    Text(voltageText)
                        .foregroundStyle(Neon.cyan)
                    Text("•")
                        .foregroundStyle(.white.opacity(0.5))
                    Text(currentText)
                        .foregroundStyle(.white.opacity(0.92))
                }
                .font(.system(size: 12, weight: .bold, design: .rounded))
                .monospacedDigit()
            }
            .frame(maxWidth: 120)
        }
        .frame(maxWidth: .infinity)
        .overlay {
            GeometryReader { geometry in
                ZStack {
                    flare()
                        .frame(width: 48, height: 2.5)
                        .position(x: 24, y: geometry.size.height * 0.42)
                    flare()
                        .frame(width: 48, height: 2.5)
                        .position(x: geometry.size.width - 24, y: geometry.size.height * 0.42)
                }
            }
            .allowsHitTesting(false)
        }
    }

    private func flare() -> some View {
        Capsule()
            .fill(LinearGradient(colors: [.clear, Neon.cyan.opacity(0.9), .clear],
                                 startPoint: .leading, endPoint: .trailing))
            .shadow(color: Neon.cyan.opacity(0.8), radius: 5)
    }

    private var activeReadings: [CuktechPortReading] {
        ble.portReadings.values.filter { $0.isActive }
    }

    private var gaugeRatio: Double {
        guard ble.isAuthenticated else { return 0 }
        return min(max(ble.totalWatts / 140.0, 0), 1)
    }

    private var isGaugeSpinning: Bool {
        guard ble.isAuthenticated else { return false }
        if ble.totalWatts > 0.1 { return true }
        return ble.portReadings.values.contains { $0.isActive && $0.currentAmps > 0.05 }
    }

    private var totalText: String {
        ble.isAuthenticated ? String(format: "%.1f", ble.totalWatts) : "—"
    }

    private var voltageText: String {
        guard ble.isAuthenticated, !activeReadings.isEmpty else { return "— V" }
        let average = activeReadings.reduce(0) { $0 + $1.voltageVolts } / Double(activeReadings.count)
        return String(format: "%.1f V", average)
    }

    private var currentText: String {
        guard ble.isAuthenticated, !activeReadings.isEmpty else { return "— A" }
        let average = activeReadings.reduce(0) { $0 + $1.currentAmps } / Double(activeReadings.count)
        return String(format: "%.2f A", average)
    }

    // MARK: Bốn cổng

    private var portsSection: some View {
        ZStack(alignment: .top) {
            PortRoutingCanvas(routeHeight: routeHeight, cardHeight: cardHeight, rowSpacing: rowSpacing,
                              flows: portFlows)
                .frame(height: routeHeight + cardHeight * 2 + rowSpacing)
                .allowsHitTesting(false)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: columnSpacing),
                                GridItem(.flexible(), spacing: columnSpacing)],
                      spacing: rowSpacing) {
                ForEach(1...4, id: \.self) { port in
                    portCard(port)
                }
            }
            .padding(.top, routeHeight)
        }
        .frame(height: routeHeight + cardHeight * 2 + rowSpacing)
    }

    /// Cường độ dòng điện trên từng nhánh (0…1) để vẽ hiệu ứng điện chạy dọc dây neon.
    private var portFlows: [Int: Double] {
        var result: [Int: Double] = [:]
        for port in 1...4 {
            guard let reading = ble.portReadings[port],
                  reading.isActive, reading.currentAmps > 0.05, reading.watts > 0.1 else { continue }
            result[port] = min(max(reading.watts / 100.0, 0.15), 1.0)
        }
        return result
    }

    private func portCard(_ port: Int) -> some View {
        let tint = portTint(port)
        let reading = ble.portReadings[port]
        let maskEnabled = (ble.portMask.map { ($0 & UInt32(1 << (port - 1))) != 0 }) ?? false
        let readingActive = reading?.isActive ?? false
        // Cổng đang có dòng ra thì luôn hiển thị thông số, kể cả khi bit trong mặt nạ cổng chưa bật
        // (cổng A có thể báo nguồn mà không nằm trong mặt nạ điều khiển).
        let charging = readingActive && (reading?.currentAmps ?? 0) > 0.05 && (reading?.watts ?? 0) > 0.1
        let enabled = maskEnabled || charging
        let watts = charging ? (reading?.watts ?? 0) : 0
        let live = ble.isAuthenticated
        let isLeftColumn = port == 1 || port == 3
        let protocolInfo = ble.portProtocols[port]
        let protocolText: String? = {
            guard charging, let protocolInfo, let name = protocolInfo.label else { return nil }
            return protocolInfo.watts > 0 ? "\(name) \(protocolInfo.watts)W" : name
        }()
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 4) {
                portTitle(port, tint: tint)
                if let protocolText { protocolBadge(protocolText, tint: tint) }
                Spacer(minLength: 0)
            }
            .frame(height: 18)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(String(format: "%.1f", watts))
                    .font(.system(size: 24, weight: .black, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(tint)
                    .shadow(color: tint.opacity(0.65), radius: 6)
                    .lineLimit(1)
                Text("W")
                    .font(.system(size: 12, weight: .heavy, design: .rounded))
                    .foregroundStyle(tint.opacity(0.9))
            }
            .padding(.top, 1)
            Text(charging
                 ? String(format: "%.1f V • %.2f A", reading?.voltageVolts ?? 0, reading?.currentAmps ?? 0)
                 : "- V • - A")
                .font(.system(size: 10, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(charging ? Color.white.opacity(0.88) : Color.white.opacity(0.42))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .padding(.top, 2)
            Spacer(minLength: 0)
            HStack(alignment: .bottom, spacing: 5) {
                portStatus(tint: tint, charging: charging, enabled: enabled, live: live)
                Spacer(minLength: 1)
                timerButton(port, tint: tint)
            }
            .padding(.top, 2)
        }
        .padding(.leading, 10)
        .padding(.trailing, 46)
        .padding(.top, 7)
        .padding(.bottom, 6)
        .frame(maxWidth: .infinity, minHeight: cardHeight, maxHeight: cardHeight, alignment: .topLeading)
        .overlay(alignment: .topTrailing) {
            VStack(alignment: .trailing, spacing: 7) {
                ChargingBars(active: charging, tint: tint)
                PortSocketGlyph(usbA: port == 4, tint: tint.opacity(charging ? 0.95 : 0.7))
                NeonSwitch(isOn: enabled, tint: tint, disabled: !live || ble.portMask == nil) {
                    togglePort(port)
                }
            }
            .padding(.trailing, 11)
            .padding(.top, 3)
        }
        .overlay(alignment: .bottomTrailing) {
            if charging {
                Sparkline(values: wattHistory[port] ?? [], tint: tint)
                    .frame(width: 34, height: 15)
                    .padding(.trailing, 11)
                    .padding(.bottom, 6)
            }
        }
        .background(
            TechCardShape()
                .fill(LinearGradient(colors: [tint.opacity(charging ? 0.26 : 0.10), Neon.panelBottom.opacity(0.96)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
        )
        .overlay(
            TechCardShape()
                .stroke(tint.opacity(charging ? 0.95 : 0.50), lineWidth: charging ? 1.5 : 1.1)
        )
        .overlay(alignment: isLeftColumn ? .trailing : .leading) {
            Circle()
                .fill(tint)
                .frame(width: 6.5, height: 6.5)
                .shadow(color: tint.opacity(0.9), radius: 5)
                .offset(x: isLeftColumn ? 3.2 : -3.2, y: cardHeight * 0.08)
        }
        .shadow(color: tint.opacity(charging ? 0.28 : 0.10), radius: charging ? 11 : 6)
    }

    private func portTitle(_ port: Int, tint: Color) -> some View {
        Text(portLabel(port))
            .font(.system(size: 17, weight: .black, design: .rounded))
            .foregroundStyle(tint)
            .shadow(color: tint.opacity(0.75), radius: 5)
            .lineLimit(1)
    }

    private func protocolBadge(_ text: String, tint: Color) -> some View {
        Text(text)
            .font(.system(size: 7.5, weight: .bold, design: .rounded))
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .foregroundStyle(tint)
            .padding(.horizontal, 4)
            .padding(.vertical, 2)
            .background(Capsule().fill(tint.opacity(0.16)))
            .overlay(Capsule().stroke(tint.opacity(0.55), lineWidth: 1))
    }

    private func timerButton(_ port: Int, tint: Color) -> some View {
        let minutes = Int(ble.portCountdowns[port] ?? 0)
        return Button {
            timerPort = port
        } label: {
            if minutes > 0 {
                HStack(spacing: 2) {
                    Image(systemName: "timer")
                        .font(.system(size: 8, weight: .bold))
                    Text("\(minutes)")
                        .font(.system(size: 7.5, weight: .bold))
                        .monospacedDigit()
                }
                .foregroundStyle(tint)
                .padding(.horizontal, 4)
                .padding(.vertical, 2)
                .background(Capsule().fill(tint.opacity(0.18)))
                .overlay(Capsule().stroke(tint.opacity(0.75), lineWidth: 1))
            } else {
                Image(systemName: "timer")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.55))
                    .frame(width: 15, height: 15)
            }
        }
        .buttonStyle(.plain)
        .disabled(!ble.isAuthenticated)
        .opacity(ble.isAuthenticated ? 1 : 0.5)
    }

    private func portStatus(tint: Color, charging: Bool, enabled: Bool, live: Bool) -> some View {
        HStack(spacing: 4) {
            if charging {
                Circle()
                    .fill(tint)
                    .frame(width: 6, height: 6)
                    .shadow(color: tint.opacity(0.9), radius: 4)
                Text("Đang sạc")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(.white.opacity(0.92))
            } else if !live {
                Image(systemName: "powerplug")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.45))
                Text("Chưa có dữ liệu")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.5))
            } else if !enabled && ble.portMask != nil {
                Image(systemName: "power")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(tint.opacity(0.7))
                Text("Đã tắt")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.55))
            } else {
                Image(systemName: "powerplug")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.5))
                Text("Chưa cắm")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.62))
            }
        }
        .lineLimit(1)
    }

    private func togglePort(_ port: Int) {
        let enabled = (ble.portMask.map { ($0 & UInt32(1 << (port - 1))) != 0 }) ?? false
        Task { @MainActor in
            if !(await ble.setPort(port, enabled: !enabled)) {
                alertText = "Không xác minh được lệnh cho cổng \(portLabel(port))."
                showAlert = true
            }
        }
    }

    private func updateHistory(_ readings: [Int: CuktechPortReading]) {
        for port in 1...4 {
            var values = wattHistory[port] ?? []
            values.append(readings[port]?.watts ?? 0)
            if values.count > 24 { values.removeFirst(values.count - 24) }
            wattHistory[port] = values
        }
    }

    // MARK: Chế độ sạc

    private var modesPanel: some View {
        NeonPanel("CHẾ ĐỘ SẠC", headerTrailing: AnyView(overnightChip)) {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)],
                      spacing: 6) {
                ForEach(modes) { mode in
                    modeCard(mode)
                }
            }
        }
    }

    private var overnightChip: some View {
        Button { showOvernight = true } label: {
            HStack(spacing: 3) {
                Image(systemName: "moon.stars.fill")
                    .font(.system(size: 8, weight: .bold))
                Text("QUA ĐÊM")
                    .font(.system(size: 8, weight: .black, design: .rounded))
                    .tracking(0.4)
            }
            .foregroundStyle(Neon.magenta)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(Capsule().fill(Neon.magenta.opacity(0.16)))
            .overlay(Capsule().stroke(Neon.magenta.opacity(0.75), lineWidth: 1))
            .shadow(color: Neon.magenta.opacity(0.35), radius: 5)
        }
        .buttonStyle(.plain)
    }

    private func modeCard(_ mode: ChargeMode) -> some View {
        let active = selectedScene == mode.id
        return Button {
            Task { @MainActor in
                if await ble.setScene(mode.id) {
                    selectedScene = mode.id
                } else {
                    alertText = "Không xác minh được chế độ trên củ sạc."
                    showAlert = true
                }
            }
        } label: {
            HStack(spacing: 6) {
                ZStack {
                    RoundedRectangle(cornerRadius: 7)
                        .fill(mode.tint.opacity(active ? 0.30 : 0.12))
                        .frame(width: 24, height: 24)
                    Image(systemName: mode.symbol)
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(mode.tint)
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(mode.title)
                        .font(.system(size: 9.5, weight: .black, design: .rounded))
                        .tracking(0.2)
                        .foregroundStyle(mode.tint)
                        .lineLimit(1)
                        .minimumScaleFactor(0.65)
                    Text(mode.subtitle)
                        .font(.system(size: 7.5, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.72))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                if active {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(mode.tint)
                        .shadow(color: mode.tint.opacity(0.8), radius: 5)
                }
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, minHeight: 36, maxHeight: 36, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 10)
                    .fill(LinearGradient(colors: [mode.tint.opacity(active ? 0.34 : 0.10),
                                                  mode.tint.opacity(active ? 0.14 : 0.03)],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
            )
            .overlay(RoundedRectangle(cornerRadius: 10)
                .stroke(mode.tint.opacity(active ? 0.95 : 0.45), lineWidth: active ? 1.5 : 1))
            .shadow(color: mode.tint.opacity(active ? 0.35 : 0.08), radius: active ? 9 : 5)
        }
        .buttonStyle(.plain)
        .disabled(!ble.isAuthenticated)
        .opacity(ble.isAuthenticated ? 1 : 0.78)
    }

    // MARK: Màn hình củ sạc

    private var screenPanel: some View {
        NeonPanel("MÀN HÌNH CỦ SẠC") {
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 5) {
                    Text("Tự tắt màn hình:")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.82))
                        .lineLimit(1)
                        .fixedSize()
                    Spacer(minLength: 2)
                    ForEach(timeouts) { option in
                        timeoutChip(option)
                    }
                }
                .frame(height: 22)
                HStack(spacing: 10) {
                    toggleItem(title: "Tắt khi rảnh", isOn: ble.screenOffIdle ?? false) {
                        setBoolSetting(0x13, value: !(ble.screenOffIdle ?? false),
                                       failure: "Không xác minh được cài đặt tắt khi rảnh.")
                    }
                    toggleItem(title: "Khóa xoay màn hình", isOn: ble.screenDirLock ?? false) {
                        setBoolSetting(0x14, value: !(ble.screenDirLock ?? false),
                                       failure: "Không xác minh được cài đặt khóa xoay màn hình.")
                    }
                    Spacer(minLength: 0)
                }
                .frame(height: 22)
                HStack(spacing: 10) {
                    toggleItem(title: "Sạc nhỏ giọt cổng A", isOn: ble.usbALowCurrent ?? false) {
                        setBoolSetting(0x0F, value: !(ble.usbALowCurrent ?? false),
                                       failure: "Không xác minh được cài đặt sạc nhỏ giọt cổng A.")
                    }
                    toggleItem(title: "BOOST", isOn: boost) {
                        toggleBoost()
                    }
                    Spacer(minLength: 0)
                    temperatureBadge
                }
                .frame(height: 22)
            }
        }
    }

    private func timeoutChip(_ option: TimeoutOption) -> some View {
        let active = screenTimeout == option.id
        return Button {
            Task { @MainActor in
                if await ble.setScreenTimeout(option.id) {
                    screenTimeout = option.id
                } else {
                    alertText = "Không xác minh được thời gian tắt màn hình."
                    showAlert = true
                }
            }
        } label: {
            Text(option.label)
                .font(.system(size: 8, weight: .bold))
                .lineLimit(1)
                .fixedSize()
                .foregroundStyle(active ? Neon.ink : Color.white.opacity(0.8))
                .padding(.horizontal, 6)
                .padding(.vertical, 5)
                .background(chipFill(active: active), in: Capsule())
                .overlay(Capsule().stroke(Neon.cyan.opacity(active ? 0.95 : 0.30), lineWidth: 1))
                .shadow(color: Neon.cyan.opacity(active ? 0.45 : 0), radius: 6)
        }
        .buttonStyle(.plain)
        .disabled(!ble.isAuthenticated)
        .opacity(ble.isAuthenticated ? 1 : 0.7)
    }

    private func chipFill(active: Bool) -> LinearGradient {
        if active {
            return LinearGradient(colors: [Neon.cyan, Color(red: 0.35, green: 0.78, blue: 1.0)],
                                  startPoint: .topLeading, endPoint: .bottomTrailing)
        }
        return LinearGradient(colors: [Color.white.opacity(0.08), Color.white.opacity(0.03)],
                              startPoint: .top, endPoint: .bottom)
    }

    private func toggleItem(title: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        HStack(spacing: 6) {
            NeonSwitch(isOn: isOn, tint: Neon.cyan, disabled: !ble.isAuthenticated, action: action)
            Text(title)
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(.white.opacity(0.85))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
    }

    private var temperatureBadge: some View {
        HStack(spacing: 4) {
            Image(systemName: "thermometer.medium")
                .font(.system(size: 10, weight: .bold))
            Text("Nhiệt độ —")
                .font(.system(size: 8, weight: .bold))
                .lineLimit(1)
        }
        .foregroundStyle(Neon.cyan)
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: 7).fill(Neon.cyan.opacity(0.10)))
        .overlay(RoundedRectangle(cornerRadius: 7).stroke(Neon.cyan.opacity(0.55), lineWidth: 1))
    }

    private func setBoolSetting(_ piid: UInt16, value: Bool, failure: String) {
        Task { @MainActor in
            if !(await ble.setBool(piid, value: value)) {
                alertText = failure
                showAlert = true
            }
        }
    }

    /// BOOST đặt củ sạc sang chế độ MAX PORT (3), tắt BOOST trả về AI AUTO (1).
    private func toggleBoost() {
        let target: UInt8 = boost ? 1 : 3
        Task { @MainActor in
            if await ble.setScene(target) {
                boost = target == 3
                selectedScene = target
            } else {
                alertText = "Không xác minh được chế độ BOOST trên củ sạc."
                showAlert = true
            }
        }
    }

    // MARK: Chân trang

    private var footer: some View {
        HStack {
            Text("Phiên bản 1.0.0 • Cuktech OS Hub")
                .font(.system(size: 9, weight: .medium))
                .foregroundStyle(.white.opacity(0.7))
                .lineLimit(1)
            Spacer(minLength: 6)
            HStack(spacing: 4) {
                Circle()
                    .fill(ble.isAuthenticated ? Neon.green : Neon.amber)
                    .frame(width: 5.5, height: 5.5)
                    .shadow(color: (ble.isAuthenticated ? Neon.green : Neon.amber).opacity(0.9), radius: 4)
                Text(ble.isAuthenticated ? "Hoạt động tốt" : "Chờ kết nối")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(ble.isAuthenticated ? Neon.green : Neon.amber)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 2)
    }

    // MARK: Kết nối Bluetooth

    private var bluetoothDiagnostics: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("Chi tiết Bluetooth")
                .font(.caption.weight(.bold))
                .foregroundStyle(.white.opacity(0.75))
            Text("Firmware: \(ble.firmwareVersion)")
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(.white.opacity(0.65))
            ForEach(ble.discovered) { item in
                Text("\(shortUUID(item.service)) · \(shortUUID(item.id)) · \(item.properties)")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.65))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.05)))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.white.opacity(0.15), lineWidth: 1))
    }

    private func shortUUID(_ value: String) -> String {
        let first = value.split(separator: "-").first.map(String.init) ?? value
        if first.count == 8 && first.lowercased().hasPrefix("0000") {
            return String(first.dropFirst(4))
        }
        return first
    }

    private var tokenPanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Nhập mã token MiOT")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white)
            Text("Dán mã token 24 ký tự hex của củ sạc. Mã chỉ lưu trong Keychain trên iPhone này; lưu xong ô nhập tự ẩn.")
                .font(.caption)
                .foregroundStyle(.white.opacity(0.7))
            HStack(spacing: 8) {
                TextField("Mã token 24 ký tự hex", text: $tokenInput)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .padding(.horizontal, 10)
                    .padding(.vertical, 9)
                    .background(RoundedRectangle(cornerRadius: 9).fill(Color.white.opacity(0.10)))
                    .foregroundStyle(.white)
                Button("Lưu mã") {
                    ble.saveToken(hex: tokenInput)
                    tokenInput = ""
                }
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(Neon.cyan)
                .padding(.horizontal, 10)
                .padding(.vertical, 9)
                .background(RoundedRectangle(cornerRadius: 9).fill(Neon.cyan.opacity(0.14)))
                .overlay(RoundedRectangle(cornerRadius: 9).stroke(Neon.cyan.opacity(0.6), lineWidth: 1))
                .disabled(tokenInput.trimmingCharacters(in: .whitespacesAndNewlines).count != 24)
            }
            Button {
                showXiaomiLogin = true
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "qrcode")
                    Text("Đăng nhập Xiaomi bằng mã QR để tự lấy mã token")
                        .multilineTextAlignment(.leading)
                        .lineLimit(2)
                    Spacer(minLength: 0)
                }
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(Neon.cyan)
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(RoundedRectangle(cornerRadius: 9).fill(Neon.cyan.opacity(0.12)))
                .overlay(RoundedRectangle(cornerRadius: 9).stroke(Neon.cyan.opacity(0.5), lineWidth: 1))
            }
            .buttonStyle(.plain)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color.white.opacity(0.06)))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Neon.cyan.opacity(0.35), lineWidth: 1))
    }

    private var bluetoothSheet: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text(ble.status)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                    Text(ble.protocolStatus)
                        .font(.caption)
                        .foregroundStyle(ble.isAuthenticated ? Neon.green : Neon.amber)
                    if ble.status.contains("quyền") || ble.status.contains("tắt") {
                        Button("Mở Cài đặt để bật Bluetooth / cấp quyền") {
                            if let url = URL(string: UIApplication.openSettingsURLString) {
                                UIApplication.shared.open(url)
                            }
                        }
                        .font(.footnote.weight(.bold))
                        .foregroundStyle(Neon.cyan)
                    }
                    if !ble.hasToken || ble.needsToken {
                        tokenPanel
                    } else {
                        Button("Nhập lại mã token") { ble.requestTokenUpdate() }
                            .font(.footnote.weight(.bold))
                            .foregroundStyle(Neon.cyan)
                    }
                    if let name = ble.connectedName {
                        Label(name, systemImage: "checkmark.circle.fill")
                            .foregroundStyle(Neon.green)
                        Button("NGẮT KẾT NỐI", role: .destructive) { ble.disconnect() }
                    }
                    HStack(spacing: 10) {
                        Button(ble.isScanning ? "ĐANG QUÉT…" : "QUÉT THIẾT BỊ CUKTECH") { ble.scan() }
                            .font(.footnote.weight(.bold))
                            .foregroundStyle(Neon.cyan)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 9)
                            .background(RoundedRectangle(cornerRadius: 9).fill(Neon.cyan.opacity(0.14)))
                            .overlay(RoundedRectangle(cornerRadius: 9).stroke(Neon.cyan.opacity(0.6), lineWidth: 1))
                            .disabled(ble.isScanning)
                        if ble.hasSavedDevice {
                            Button("KẾT NỐI LẠI") { ble.reconnectSaved() }
                                .font(.footnote.weight(.bold))
                                .foregroundStyle(Neon.green)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 9)
                                .background(RoundedRectangle(cornerRadius: 9).fill(Neon.green.opacity(0.14)))
                                .overlay(RoundedRectangle(cornerRadius: 9).stroke(Neon.green.opacity(0.6), lineWidth: 1))
                        }
                    }
                    if ble.hasSavedDevice {
                        Text("Thiết bị đã lưu · App tự kết nối lại khi mở")
                            .font(.caption)
                            .foregroundStyle(Neon.green)
                    }
                    if ble.devices.isEmpty && !ble.isScanning {
                        Text("Chưa thấy thiết bị nào. Bật Bluetooth, đóng hẳn ứng dụng Mi Home trên máy này và máy khác (củ sạc chỉ nhận một kết nối Bluetooth), rồi bấm QUÉT THIẾT BỊ.")
                            .font(.caption2)
                            .foregroundStyle(.white.opacity(0.6))
                    }
                    ForEach(ble.devices) { device in
                        Button {
                            ble.connect(device.id)
                            showBluetooth = false
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: "dot.radiowaves.left.and.right")
                                    .foregroundStyle(Neon.cyan)
                                Text(device.name)
                                    .foregroundStyle(.white)
                                    .lineLimit(1)
                                Spacer(minLength: 4)
                                Text("\(device.rssi) dBm")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 9)
                            .background(RoundedRectangle(cornerRadius: 9).fill(Color.white.opacity(0.08)))
                            .overlay(RoundedRectangle(cornerRadius: 9).stroke(Neon.cyan.opacity(0.3), lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }
                    if !ble.discovered.isEmpty || ble.firmwareVersion != "Chưa đọc" {
                        bluetoothDiagnostics
                    }
                    if !ble.isAuthenticated {
                        Text("Dữ liệu công suất và điều khiển nâng cao cần xác thực MiOT bằng token thiết bị hợp lệ.")
                            .font(.caption2)
                            .foregroundStyle(Neon.amber)
                    }
                }
                .padding()
                .frame(maxWidth: .infinity, alignment: .leading)
                .onAppear {
                    if ble.connectedName == nil && !ble.isScanning && ble.devices.isEmpty {
                        ble.scan()
                    }
                }
            }
            .background(background.ignoresSafeArea())
            .sheet(isPresented: $showXiaomiLogin) {
                XiaomiLoginSheet(client: xiaomi) { token, _ in
                    ble.saveToken(hex: token)
                }
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
            }
            .navigationTitle("Kết nối Bluetooth")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Đóng") { showBluetooth = false }.foregroundStyle(Neon.cyan)
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}

// MARK: - Đồng hồ vòng neon

private func neonArc(center: CGPoint, radius: CGFloat, from: Double, to: Double) -> Path {
    var path = Path()
    path.addArc(center: center, radius: radius,
                startAngle: .degrees(from - 90),
                endAngle: .degrees(to - 90),
                clockwise: false)
    return path
}

private func strokeNeon(_ context: inout GraphicsContext, path: Path, color: Color, width: CGFloat, glow: Bool) {
    if glow {
        context.stroke(path, with: .color(color.opacity(0.22)),
                       style: StrokeStyle(lineWidth: width * 3.2, lineCap: .round, lineJoin: .round))
    }
    context.stroke(path, with: .color(color),
                   style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
}

private struct GaugeRingsView: View {
    let ratio: Double
    let spinning: Bool

    var body: some View {
        TimelineView(.animation(paused: !spinning)) { timeline in
            Canvas { context, size in
                self.draw(&context, size: size, time: timeline.date.timeIntervalSinceReferenceDate)
            }
        }
    }

    private func draw(_ context: inout GraphicsContext, size: CGSize, time: TimeInterval) {
        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        let radius = min(size.width, size.height) / 2
        // Tốc độ quay cố định để vòng không bị giật khi công suất thay đổi;
        // mức công suất thể hiện qua vòng cung quét bên trong.
        let spin = (time * 64.0).truncatingRemainder(dividingBy: 360)
        let spinMain = spin
        let spinMiddle = -spin * 0.7
        let spinOuter = spin * 0.4

        strokeNeon(&context, path: neonArc(center: center, radius: radius * 0.86, from: 0, to: 360),
                   color: Neon.cyan.opacity(0.14), width: 1, glow: false)
        drawTicks(&context, center: center, radius: radius)

        let outer: [(Double, Double, Color)] = [
            (-64, -22, Neon.cyan),
            (16, 48, Neon.magenta),
            (112, 150, Neon.cyan),
            (196, 228, Neon.green),
            (246, 268, Neon.cyan),
            (282, 302, Neon.green)
        ]
        for segment in outer {
            strokeNeon(&context, path: neonArc(center: center, radius: radius * 0.93,
                                               from: segment.0 + spinOuter, to: segment.1 + spinOuter),
                       color: segment.2.opacity(0.85), width: 2.4, glow: true)
        }

        let middle: [(Double, Double, Color)] = [
            (-138, -96, Neon.green),
            (-74, -32, Neon.cyan),
            (10, 52, Neon.magenta),
            (78, 118, Neon.magenta),
            (140, 176, Neon.cyan),
            (194, 232, Neon.amber),
            (246, 288, Neon.green)
        ]
        for segment in middle {
            strokeNeon(&context, path: neonArc(center: center, radius: radius * 0.82,
                                               from: segment.0 + spinMiddle, to: segment.1 + spinMiddle),
                       color: segment.2.opacity(0.9), width: 4.5, glow: true)
        }

        let main: [(Double, Double, Color)] = [
            (-56, -8, Neon.cyan),
            (8, 52, Neon.magenta),
            (66, 108, Neon.magenta),
            (122, 166, Neon.cyan),
            (180, 224, Neon.amber),
            (238, 284, Neon.green),
            (296, 340, Neon.cyan)
        ]
        for segment in main {
            strokeNeon(&context, path: neonArc(center: center, radius: radius * 0.70,
                                               from: segment.0 + spinMain, to: segment.1 + spinMain),
                       color: segment.2, width: 8.5, glow: true)
        }

        strokeNeon(&context, path: neonArc(center: center, radius: radius * 0.56, from: 0, to: 360),
                   color: .white.opacity(0.08), width: 2.4, glow: false)
        if ratio > 0 {
            let sweep = max(0.02, min(1.0, ratio))
            strokeNeon(&context, path: neonArc(center: center, radius: radius * 0.56,
                                               from: 150, to: 150 + sweep * 240),
                       color: Neon.cyan.opacity(0.95), width: 2.4, glow: true)
        }
    }

    private func drawTicks(_ context: inout GraphicsContext, center: CGPoint, radius: CGFloat) {
        // Gom toàn bộ vạch chia vào hai Path để mỗi khung hình chỉ cần 2 lần vẽ.
        var minor = Path()
        var major = Path()
        for index in 0..<72 {
            let degrees = Double(index) * 5.0 - 90.0
            let radians = degrees * Double.pi / 180.0
            let isMajor = index % 6 == 0
            let inner = radius * (isMajor ? 0.965 : 0.975)
            let outerRadius = radius * 0.985
            let start = CGPoint(x: center.x + CGFloat(cos(radians)) * inner,
                                y: center.y + CGFloat(sin(radians)) * inner)
            let end = CGPoint(x: center.x + CGFloat(cos(radians)) * outerRadius,
                              y: center.y + CGFloat(sin(radians)) * outerRadius)
            if isMajor {
                major.move(to: start)
                major.addLine(to: end)
            } else {
                minor.move(to: start)
                minor.addLine(to: end)
            }
        }
        context.stroke(major, with: .color(Neon.cyan.opacity(0.35)),
                       style: StrokeStyle(lineWidth: 1, lineCap: .round))
        context.stroke(minor, with: .color(Neon.cyan.opacity(0.18)),
                       style: StrokeStyle(lineWidth: 1, lineCap: .round))
    }
}

// MARK: - Sóng công suất

private struct LiveWaveform: View {
    let active: Bool
    let tint: Color

    var body: some View {
        TimelineView(.animation) { timeline in
            Canvas { context, size in
                self.draw(&context, size: size, time: timeline.date.timeIntervalSinceReferenceDate)
            }
        }
    }

    private func draw(_ context: inout GraphicsContext, size: CGSize, time: Double) {
        let centerY = size.height / 2
        let amplitude = active ? size.height * 0.30 : size.height * 0.08
        let speed = active ? 2.8 : 0.9
        let layers: [(offset: Double, color: Color, width: CGFloat)] = [
            (0.0, tint, 1.6),
            (1.6, Neon.magenta, 1.0)
        ]
        for layer in layers {
            var path = Path()
            let steps = 56
            for step in 0...steps {
                let progress = Double(step) / Double(steps)
                let x = size.width * CGFloat(progress)
                let envelope = sin(progress * Double.pi)
                let wave = sin(progress * Double.pi * 3.0 + time * speed + layer.offset)
                let y = centerY + CGFloat(wave * envelope) * amplitude
                if step == 0 {
                    path.move(to: CGPoint(x: x, y: y))
                } else {
                    path.addLine(to: CGPoint(x: x, y: y))
                }
            }
            context.stroke(path, with: .color(layer.color.opacity(0.25)),
                           style: StrokeStyle(lineWidth: layer.width * 3.0, lineCap: .round, lineJoin: .round))
            context.stroke(path, with: .color(layer.color.opacity(0.95)),
                           style: StrokeStyle(lineWidth: layer.width, lineCap: .round, lineJoin: .round))
        }
    }
}

// MARK: - Dây neon nối đồng hồ với cổng

private struct PortRoutingCanvas: View {
    let routeHeight: CGFloat
    let cardHeight: CGFloat
    let rowSpacing: CGFloat
    let flows: [Int: Double]

    var body: some View {
        TimelineView(.animation(paused: flows.isEmpty)) { timeline in
            Canvas { context, size in
                self.draw(&context, size: size, time: timeline.date.timeIntervalSinceReferenceDate)
            }
        }
    }

    private func draw(_ context: inout GraphicsContext, size: CGSize, time: TimeInterval) {
        let centerX = size.width / 2
        let rowOne = routeHeight + cardHeight * 0.58
        let rowTwo = routeHeight + cardHeight + rowSpacing + cardHeight * 0.58
        // Bốn nhánh đi trong kênh giữa, mỗi nhánh một làn riêng để không cắt nhau:
        // hàng trên (C1, C2) đi làn ngoài, hàng dưới (C3, A) đi làn trong.
        let edge: CGFloat = 29
        let runs: [(side: CGFloat, rowY: CGFloat, trunk: CGFloat, port: Int)] = [
            (-1, rowOne, 12, 1),
            (1, rowOne, 12, 2),
            (-1, rowTwo, 4, 3),
            (1, rowTwo, 4, 4)
        ]
        for run in runs {
            let tint = portTint(run.port)
            let trunkX = centerX + run.side * run.trunk
            let endX = centerX + run.side * edge
            var path = Path()
            path.move(to: CGPoint(x: trunkX, y: 0))
            path.addLine(to: CGPoint(x: trunkX, y: run.rowY - 14))
            path.addQuadCurve(to: CGPoint(x: endX, y: run.rowY),
                              control: CGPoint(x: trunkX, y: run.rowY))
            let power = flows[run.port] ?? 0
            if power > 0 {
                // Có dòng điện qua nhánh: nền sáng hơn và các vệt LED chạy dọc dây,
                // đổi màu liên tục kiểu đèn ROG. Dòng càng lớn chạy càng nhanh.
                strokeNeon(&context, path: path, color: tint.opacity(0.55), width: 1.8, glow: true)
                drawFlowLayers(&context, path: path, power: power, time: time)
            } else {
                strokeNeon(&context, path: path, color: tint.opacity(0.62), width: 1.8, glow: true)
            }
        }
    }

    private func drawFlowLayers(_ context: inout GraphicsContext, path: Path,
                                power: Double, time: TimeInterval) {
        let unit = max(0, min(1, power))
        let speed = 46.0 + (24.0 + unit * 78.0)
        let cycle = 26.0
        let phase = (time * speed).truncatingRemainder(dividingBy: cycle)
        // Mỗi nhánh lệch pha màu một chút để bốn dây không đổi màu giống hệt nhau.
        let hueBase = Double(path.boundingRect.minX + path.boundingRect.minY) * 0.004
        // Vệt chính: màu hue xoay vòng liên tục.
        context.stroke(path, with: .color(spectrumColor(time, offset: hueBase, opacity: 0.30)),
                       style: StrokeStyle(lineWidth: 7.0, lineCap: .round, dash: [8, cycle - 8], dashPhase: -phase))
        context.stroke(path, with: .color(spectrumColor(time, offset: hueBase, opacity: 0.97)),
                       style: StrokeStyle(lineWidth: 2.4, lineCap: .round, dash: [8, cycle - 8], dashPhase: -phase))
        // Vệt xen kẽ lệch màu 1/3 vòng và lệch vị trí, nối đuôi nhau như dải RGB.
        context.stroke(path, with: .color(spectrumColor(time, offset: hueBase + 0.33, opacity: 0.88)),
                       style: StrokeStyle(lineWidth: 1.7, lineCap: .round,
                                          dash: [5, cycle - 5], dashPhase: -(phase + 9)))
        let sparkOpacity = 0.25 + 0.60 * (0.5 + 0.5 * sin(time * 3.4 + 1.3))
        context.stroke(path, with: .color(Color.white.opacity(sparkOpacity)),
                       style: StrokeStyle(lineWidth: 1.1, lineCap: .round,
                                          dash: [2.4, cycle - 2.4], dashPhase: -(phase + 12)))
    }

    /// Màu chạy vòng quanh bảng màu theo thời gian (đèn LED RGB kiểu ROG).
    private func spectrumColor(_ time: TimeInterval, offset: Double, opacity: Double) -> Color {
        var hue = (time * 0.22 + offset).truncatingRemainder(dividingBy: 1)
        if hue < 0 { hue += 1 }
        return Color(hue: hue, saturation: 0.95, brightness: 1.0).opacity(opacity)
    }
}

// MARK: - Khối giao diện neon

private struct NeonPanel<Content: View>: View {
    let title: String
    var headerTrailing: AnyView? = nil
    let content: Content

    init(_ title: String, headerTrailing: AnyView? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.headerTrailing = headerTrailing
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 7) {
                Text(title)
                    .font(.system(size: 9.5, weight: .black, design: .rounded))
                    .tracking(1.1)
                    .foregroundStyle(Neon.cyan)
                    .shadow(color: Neon.cyan.opacity(0.6), radius: 5)
                    .lineLimit(1)
                StripeAccent()
                Spacer(minLength: 0)
                if let headerTrailing {
                    headerTrailing
                }
            }
            .frame(height: 14)
            content
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 13)
                .fill(LinearGradient(colors: [Neon.panelTop.opacity(0.92), Neon.panelBottom.opacity(0.92)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
        )
        .overlay(RoundedRectangle(cornerRadius: 13).stroke(Neon.cyan.opacity(0.45), lineWidth: 1))
        .shadow(color: Neon.cyan.opacity(0.10), radius: 9)
    }
}

private struct StripeAccent: View {
    var body: some View {
        HStack(spacing: 2.5) {
            ForEach(0..<5, id: \.self) { index in
                Parallelogram()
                    .fill(Neon.cyan.opacity(0.85 - Double(index) * 0.15))
                    .frame(width: 7, height: 8)
                    .shadow(color: Neon.cyan.opacity(0.5), radius: 3)
            }
        }
    }
}

private struct Parallelogram: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX + rect.width * 0.45, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX - rect.width * 0.45, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

private struct TechCardShape: Shape {
    /// Thẻ bo góc, cạnh trên hạ bậc về phía phải để chừa khay cho 3 gạch sạc.
    var corner: CGFloat = 12
    var shelf: CGFloat = 12
    var shelfStart: CGFloat = 0.58

    func path(in rect: CGRect) -> Path {
        let notchX = rect.minX + rect.width * shelfStart
        let shelfY = rect.minY + shelf

        func roundedRectPath() -> Path {
            var path = Path()
            path.move(to: CGPoint(x: notchX, y: rect.minY))
            path.addLine(to: CGPoint(x: notchX + 10, y: shelfY))
            path.addLine(to: CGPoint(x: rect.maxX - shelf, y: shelfY))
            path.addQuadCurve(to: CGPoint(x: rect.maxX, y: shelfY + shelf),
                              control: CGPoint(x: rect.maxX, y: shelfY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - corner))
            path.addQuadCurve(to: CGPoint(x: rect.maxX - corner, y: rect.maxY),
                              control: CGPoint(x: rect.maxX, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.minX + corner, y: rect.maxY))
            path.addQuadCurve(to: CGPoint(x: rect.minX, y: rect.maxY - corner),
                              control: CGPoint(x: rect.minX, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + corner))
            path.addQuadCurve(to: CGPoint(x: rect.minX + corner, y: rect.minY),
                              control: CGPoint(x: rect.minX, y: rect.minY))
            path.addLine(to: CGPoint(x: notchX, y: rect.minY))
            path.closeSubpath()
            return path
        }
        return roundedRectPath()
    }
}

/// Ba gạch chéo ở góc trên phải thẻ cổng; khi đang sạc thì sáng chạy lần lượt từ trái sang phải.
private struct ChargingBars: View {
    let active: Bool
    let tint: Color

    var body: some View {
        TimelineView(.animation(paused: !active)) { timeline in
            let time = timeline.date.timeIntervalSinceReferenceDate
            HStack(spacing: 2.5) {
                ForEach(0..<3, id: \.self) { index in
                    let wave = active ? max(0, sin(time * 3.2 - Double(index) * 1.05)) : 0
                    let level = active ? 0.28 + 0.72 * wave : 0.34
                    Parallelogram()
                        .fill(tint.opacity(level))
                        .frame(width: 8, height: 6)
                        .shadow(color: tint.opacity(active ? 0.35 + 0.55 * wave : 0), radius: 4)
                }
            }
        }
    }
}

private struct PortSocketGlyph: View {
    let usbA: Bool
    let tint: Color

    var body: some View {
        if usbA {
            RoundedRectangle(cornerRadius: 2.5)
                .stroke(tint, lineWidth: 1.3)
                .frame(width: 22, height: 11)
                .overlay(RoundedRectangle(cornerRadius: 1).fill(tint).frame(width: 13, height: 2.6))
        } else {
            Capsule()
                .stroke(tint, lineWidth: 1.3)
                .frame(width: 22, height: 9)
                .overlay(Capsule().fill(tint).frame(width: 11, height: 1.8))
        }
    }
}

private struct NeonSwitch: View {
    let isOn: Bool
    let tint: Color
    let disabled: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                Capsule()
                    .fill(isOn ? tint.opacity(0.30) : Color.white.opacity(0.10))
                Capsule()
                    .stroke(isOn ? tint : Color.white.opacity(0.28), lineWidth: 1)
                Circle()
                    .fill(isOn ? Color.white : Color.white.opacity(0.45))
                    .frame(width: 12, height: 12)
                    .shadow(color: isOn ? tint : .clear, radius: 4)
                    .frame(maxWidth: .infinity, alignment: isOn ? .trailing : .leading)
                    .padding(.horizontal, 2)
            }
            .frame(width: 36, height: 19)
            .shadow(color: isOn ? tint.opacity(0.45) : .clear, radius: 5)
            .opacity(disabled ? 0.5 : 1)
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .animation(.easeInOut(duration: 0.16), value: isOn)
    }
}

private struct Sparkline: View {
    let values: [Double]
    let tint: Color

    var body: some View {
        GeometryReader { geometry in
            let path = line(in: geometry.size)
            ZStack {
                path.stroke(tint.opacity(0.30),
                            style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
                path.stroke(tint, style: StrokeStyle(lineWidth: 1.3, lineCap: .round, lineJoin: .round))
            }
            .shadow(color: tint.opacity(0.7), radius: 3)
        }
    }

    private func line(in size: CGSize) -> Path {
        var path = Path()
        guard values.count > 1, size.width > 0, size.height > 0 else { return path }
        let peak = max(values.max() ?? 1, 0.5)
        for (index, value) in values.enumerated() {
            let x = size.width * CGFloat(index) / CGFloat(values.count - 1)
            let ratio = CGFloat(max(0, min(1, value / peak)))
            let y = size.height * (1 - ratio) * 0.9 + 1
            let point = CGPoint(x: x, y: y)
            if index == 0 {
                path.move(to: point)
            } else {
                path.addLine(to: point)
            }
        }
        return path
    }
}


// MARK: - Hẹn giờ tắt cổng

private struct TimerTarget: Identifiable {
    let id: Int
}

private struct TimerPreset: Identifiable {
    let id: Int
    let label: String
}

private struct PortTimerSheet: View {
    let port: Int
    let tint: Color
    let current: Int
    let live: Bool
    let apply: (Int) async -> Bool

    @Environment(\.dismiss) private var dismiss
    @State private var minutesText = ""
    @State private var message: String?
    @State private var busy = false

    private let presets: [TimerPreset] = [
        TimerPreset(id: 30, label: "30 phút"),
        TimerPreset(id: 60, label: "1 giờ"),
        TimerPreset(id: 120, label: "2 giờ"),
        TimerPreset(id: 240, label: "4 giờ")
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text(current > 0
                         ? "Cổng \(portLabel(port)) sẽ tắt sau \(current) phút."
                         : "Cổng \(portLabel(port)) chưa hẹn giờ.")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)],
                              spacing: 8) {
                        ForEach(presets) { preset in
                            Button {
                                Task { @MainActor in await submit(preset.id) }
                            } label: {
                                Text(preset.label)
                                    .font(.system(size: 12, weight: .bold, design: .rounded))
                                    .foregroundStyle(tint)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 10)
                                    .background(RoundedRectangle(cornerRadius: 9).fill(tint.opacity(0.14)))
                                    .overlay(RoundedRectangle(cornerRadius: 9).stroke(tint.opacity(0.6), lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                            .disabled(!live || busy)
                        }
                    }
                    HStack(spacing: 8) {
                        TextField("Số phút", text: $minutesText)
                            .keyboardType(.numberPad)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 9)
                            .background(RoundedRectangle(cornerRadius: 9).fill(Color.white.opacity(0.10)))
                            .foregroundStyle(.white)
                        Button("Áp dụng") {
                            guard let value = Int(minutesText.trimmingCharacters(in: .whitespaces)) else {
                                message = "Nhập số phút từ 1 đến 1440."
                                return
                            }
                            Task { @MainActor in await submit(value) }
                        }
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(tint)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .background(RoundedRectangle(cornerRadius: 9).fill(tint.opacity(0.14)))
                        .overlay(RoundedRectangle(cornerRadius: 9).stroke(tint.opacity(0.6), lineWidth: 1))
                        .disabled(!live || busy)
                    }
                    if let message {
                        Text(message)
                            .font(.caption)
                            .foregroundStyle(Neon.amber)
                    }
                    if current > 0 {
                        Button(role: .destructive) {
                            Task { @MainActor in await submit(0) }
                        } label: {
                            Text("Huỷ hẹn giờ")
                                .font(.system(size: 12, weight: .bold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                                .background(RoundedRectangle(cornerRadius: 9).fill(Color.red.opacity(0.18)))
                                .overlay(RoundedRectangle(cornerRadius: 9).stroke(Color.red.opacity(0.6), lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                        .disabled(!live || busy)
                    }
                    if !live {
                        Text("Cần kết nối và xác thực MiOT trước khi đặt hẹn giờ.")
                            .font(.caption2)
                            .foregroundStyle(Neon.amber)
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(LinearGradient(colors: [Neon.panelTop, Neon.background],
                                       startPoint: .top, endPoint: .bottom).ignoresSafeArea())
            .navigationTitle("Hẹn giờ cổng \(portLabel(port))")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Đóng") { dismiss() }.foregroundStyle(Neon.cyan)
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    @MainActor
    private func submit(_ minutes: Int) async {
        guard live else {
            message = "Cần xác thực MiOT trước khi đặt hẹn giờ."
            return
        }
        if minutes != 0 && !(1...1440).contains(minutes) {
            message = "Số phút phải từ 1 đến 1440."
            return
        }
        busy = true
        let success = await apply(minutes)
        busy = false
        if success {
            dismiss()
        } else {
            message = minutes == 0
                ? "Không xoá được hẹn giờ trên củ sạc."
                : "Không xác minh được hẹn giờ trên củ sạc."
        }
    }
}


// MARK: - Đăng nhập Xiaomi bằng mã QR

private struct XiaomiLoginSheet: View {
    @ObservedObject var client: XiaomiCloudClient
    let onToken: (String, String) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                if let image = client.qrImage {
                    Image(uiImage: image)
                        .interpolation(.none)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 180, height: 180)
                        .padding(8)
                        .background(RoundedRectangle(cornerRadius: 12).fill(Color.white))
                } else {
                    ZStack {
                        RoundedRectangle(cornerRadius: 12).fill(Color.white.opacity(0.06))
                        ProgressView()
                    }
                    .frame(width: 196, height: 196)
                }
                Text(client.status)
                    .font(.footnote)
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                if let url = client.loginPageURL {
                    Button("Mở trang đăng nhập Xiaomi (ngay trên máy này)") { openURL(url) }
                        .font(.footnote.weight(.bold))
                        .foregroundStyle(Neon.cyan)
                        .multilineTextAlignment(.center)
                }
                if let error = client.errorText {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(Neon.amber)
                        .multilineTextAlignment(.center)
                    Button("Thử lại") { client.start() }
                        .font(.footnote.weight(.bold))
                        .foregroundStyle(Neon.cyan)
                }
                Spacer(minLength: 0)
            }
            .padding(18)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(LinearGradient(colors: [Neon.panelTop, Neon.background],
                                       startPoint: .top, endPoint: .bottom).ignoresSafeArea())
            .navigationTitle("Đăng nhập Xiaomi")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Đóng") {
                        client.cancel()
                        dismiss()
                    }
                    .foregroundStyle(Neon.cyan)
                }
            }
        }
        .preferredColorScheme(.dark)
        .onAppear {
            client.onToken = { token, name in
                onToken(token, name)
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 900_000_000)
                    dismiss()
                }
            }
            client.start()
        }
        .onDisappear {
            client.cancel()
            client.onToken = nil
        }
    }
}



// MARK: - Sạc qua đêm

/// Qua đêm chia giai đoạn theo giờ thức dậy: còn trên 6 giờ là Sạc, 3–6 giờ
/// là Ổn định, dưới 3 giờ là Nhỏ giọt, tới giờ thức thì ngắt hết cổng.
/// Khi đã xác thực MiOT, mỗi giai đoạn được gửi xuống củ sạc: chế độ sạc
/// (PIID 5), sạc nhỏ giọt cổng A (PIID 0x0F) và hẹn tắt từng cổng (PIID 9–12).
private struct OvernightSheet: View {
    @EnvironmentObject private var ble: BLEManager
    @Environment(\.dismiss) private var dismiss
    @AppStorage("cuktech.overnight.wake") private var storedWake: Int = 6 * 60
    @AppStorage("cuktech.overnight.ai") private var storedAI: Bool = true

    @State private var wakeMinutes: Int = 6 * 60
    @State private var aiEnabled: Bool = true
    @State private var nowMinutes: Int = 0
    @State private var nightEnded: Bool = false
    @State private var lastStage: Int?
    @State private var message: String?

    private let stages = ["Sạc", "Ổn định", "Nhỏ giọt", "Ngắt"]
    private let ticker = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.02, green: 0.05, blue: 0.09), Neon.background],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
            ScrollView {
                VStack(spacing: 12) {
                    topBar
                    heroPanel
                    planPanel
                    devicePanel
                }
                .padding(16)
            }
        }
        .preferredColorScheme(.dark)
        .onAppear {
            wakeMinutes = storedWake
            aiEnabled = storedAI
            nowMinutes = Self.currentMinutes()
            Task { @MainActor in await applyStage(force: true) }
        }
        .onReceive(ticker) { _ in tick() }
        .onDisappear {
            lastStage = nil
            Task { @MainActor in await restoreNormal() }
        }
    }

    // MARK: Giao diện

    private var topBar: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Image(systemName: "moon.stars.fill")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(Neon.magenta)
                    Text("SẠC QUA ĐÊM")
                        .font(.system(size: 15, weight: .black, design: .rounded))
                        .foregroundStyle(.white)
                }
                Text("AI giảm tải theo giai đoạn tới giờ thức dậy")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.55))
            }
            Spacer()
            Button { dismiss() } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.white.opacity(0.8))
                    .frame(width: 30, height: 30)
                    .background(Circle().fill(Color.white.opacity(0.08)))
            }
            .buttonStyle(.plain)
        }
    }

    private var heroPanel: some View {
        NeonPanel("CÒN LẠI TỚI GIỜ THỨC") {
            VStack(spacing: 10) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(nightEnded ? "Đã ngắt" : remainingText())
                        .font(.system(size: 32, weight: .black, design: .rounded))
                        .foregroundStyle(Neon.cyan)
                        .shadow(color: Neon.cyan.opacity(0.5), radius: 8)
                        .minimumScaleFactor(0.6)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(stages[stageIndex].uppercased())
                            .font(.system(size: 12, weight: .black, design: .rounded))
                            .foregroundStyle(stageColor)
                        Text(stageDetail)
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.6))
                    }
                }
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("AI QUA ĐÊM")
                            .font(.system(size: 10, weight: .black, design: .rounded))
                            .foregroundStyle(Neon.cyan)
                        Text(aiEnabled ? "Giảm tải theo giai đoạn" : "Đang tắt — sạc bình thường")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.6))
                    }
                    Spacer(minLength: 4)
                    NeonSwitch(isOn: aiEnabled, tint: Neon.cyan, disabled: false) {
                        aiEnabled.toggle()
                        storedAI = aiEnabled
                        lastStage = nil
                        Task { @MainActor in await applyStage(force: true) }
                    }
                }
            }
        }
    }

    private var planPanel: some View {
        NeonPanel("LỘ TRÌNH QUA ĐÊM") {
            VStack(spacing: 12) {
                HStack(spacing: 4) {
                    ForEach(0..<4, id: \.self) { index in
                        VStack(spacing: 5) {
                            Circle()
                                .fill(index < stageIndex ? Neon.green.opacity(0.85)
                                      : index == stageIndex ? Neon.cyan : Color.white.opacity(0.16))
                                .frame(width: 11, height: 11)
                                .shadow(color: index == stageIndex ? Neon.cyan : .clear, radius: 6)
                            Text(stages[index])
                                .font(.system(size: 9, weight: index == stageIndex ? .black : .semibold))
                                .foregroundStyle(index == stageIndex ? Neon.cyan : .white.opacity(0.55))
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                HStack(spacing: 8) {
                    Text("Thức dậy lúc")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.75))
                    Spacer(minLength: 4)
                    Button { adjustWake(-30) } label: {
                        Image(systemName: "minus")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(Neon.cyan)
                            .frame(width: 28, height: 28)
                            .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.07)))
                            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Neon.cyan.opacity(0.4), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    Text(clockText(wakeMinutes))
                        .font(.system(size: 14, weight: .black, design: .rounded))
                        .foregroundStyle(.white)
                        .frame(minWidth: 52)
                    Button { adjustWake(30) } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(Neon.cyan)
                            .frame(width: 28, height: 28)
                            .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.07)))
                            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Neon.cyan.opacity(0.4), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
                if nightEnded {
                    Button { restart() } label: {
                        Text("BẮT ĐẦU LẠI")
                            .font(.system(size: 11, weight: .black, design: .rounded))
                            .foregroundStyle(Neon.ink)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(Capsule().fill(LinearGradient(colors: [Neon.cyan, Neon.green],
                                                                      startPoint: .leading, endPoint: .trailing)))
                    }
                    .buttonStyle(.plain)
                }
                if let message {
                    Text(message)
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(Neon.amber)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private var devicePanel: some View {
        NeonPanel("THIẾT LẬP ĐÃ GỬI XUỐNG CỦ SẠC") {
            VStack(alignment: .leading, spacing: 6) {
                if ble.isAuthenticated {
                    infoRow("Chế độ sạc", sceneName(ble.selectedScene))
                    infoRow("Nhỏ giọt cổng A", (ble.usbALowCurrent ?? false) ? "Bật" : "Tắt")
                    infoRow("Hẹn tắt", countdownText())
                } else {
                    Text("Chưa xác thực MiOT — màn này chỉ tính theo đồng hồ, chưa gửi lệnh xuống củ sạc.")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(Neon.amber)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func infoRow(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.white.opacity(0.65))
            Spacer()
            Text(value)
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(Neon.cyan)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
    }

    // MARK: Tính toán

    private static func currentMinutes() -> Int {
        let comps = Calendar.current.dateComponents([.hour, .minute], from: Date())
        return (comps.hour ?? 0) * 60 + (comps.minute ?? 0)
    }

    private func remaining() -> Int {
        ((wakeMinutes - nowMinutes) % 1440 + 1440) % 1440
    }

    private var stageIndex: Int {
        if nightEnded { return 3 }
        let value = remaining()
        if value == 0 { return 3 }
        if value > 360 { return 0 }
        if value > 180 { return 1 }
        return 2
    }

    private var stageColor: Color {
        switch stageIndex {
        case 0: return Neon.green
        case 1: return Neon.amber
        case 2: return Neon.cyan
        default: return Color.white.opacity(0.7)
        }
    }

    private var stageDetail: String {
        switch stageIndex {
        case 0: return "Sạc nhanh 5V"
        case 1: return "Giữ ổn định 5V"
        case 2: return "Nhỏ giọt 5V"
        default: return "Đã ngắt sạc"
        }
    }

    private func remainingText() -> String {
        let value = remaining()
        return String(format: "%dh%02d", value / 60, value % 60)
    }

    private func clockText(_ minutes: Int) -> String {
        String(format: "%02d:%02d", minutes / 60, minutes % 60)
    }

    private func sceneName(_ scene: UInt8?) -> String {
        switch scene {
        case 1: return "AI AUTO"
        case 2: return "APPLE FOCUS"
        case 3: return "MAX PORT"
        case 4: return "BALANCED"
        default: return "—"
        }
    }

    private func countdownText() -> String {
        let parts = (1...4).compactMap { port -> String? in
            guard let value = ble.portCountdowns[port], value > 0 else { return nil }
            return "\(portLabel(port)) \(value)p"
        }
        return parts.isEmpty ? "Chưa đặt" : parts.joined(separator: " · ")
    }

    private func isPortEnabled(_ port: Int) -> Bool {
        guard let mask = ble.portMask else { return false }
        return (mask & UInt32(1 << (port - 1))) != 0
    }

    // MARK: Điều khiển

    private func tick() {
        nowMinutes = Self.currentMinutes()
        if !nightEnded && remaining() == 0 {
            nightEnded = true
            Task { @MainActor in await endNight() }
            return
        }
        Task { @MainActor in await applyStage(force: false) }
    }

    private func adjustWake(_ delta: Int) {
        wakeMinutes = ((wakeMinutes + delta) % 1440 + 1440) % 1440
        storedWake = wakeMinutes
        lastStage = nil
        Task { @MainActor in await applyStage(force: true) }
    }

    private func restart() {
        nightEnded = false
        lastStage = nil
        message = nil
        let next = (Self.currentMinutes() + 8 * 60) % 1440
        wakeMinutes = next
        storedWake = next
        Task { @MainActor in
            if ble.isAuthenticated {
                for port in 1...4 where !isPortEnabled(port) {
                    _ = await ble.setPort(port, enabled: true)
                }
            }
            await applyStage(force: true)
        }
    }

    @MainActor
    private func applyStage(force: Bool) async {
        guard ble.isAuthenticated else {
            lastStage = nil
            return
        }
        let index = stageIndex
        let token = aiEnabled ? index : 10 + index
        if !force && lastStage == token { return }
        lastStage = token

        let targetScene: UInt8 = (!aiEnabled || index == 0 || index == 3) ? 1 : 4
        if ble.selectedScene != targetScene {
            if await ble.setScene(targetScene) {
                message = nil
            } else {
                message = "Không xác minh được chế độ sạc trên củ sạc."
            }
        }
        let targetLow = aiEnabled && index == 2
        if (ble.usbALowCurrent ?? false) != targetLow {
            _ = await ble.setBool(0x0F, value: targetLow)
        }
        if index != 3 {
            let minutes = max(1, min(1440, remaining()))
            for port in 1...4 where isPortEnabled(port) {
                _ = await ble.setPortCountdown(port, minutes: minutes)
            }
        }
    }

    @MainActor
    private func endNight() async {
        guard ble.isAuthenticated else { return }
        for port in 1...4 where isPortEnabled(port) {
            _ = await ble.setPort(port, enabled: false)
        }
        if ble.selectedScene != 1 { _ = await ble.setScene(1) }
        if ble.usbALowCurrent == true { _ = await ble.setBool(0x0F, value: false) }
        lastStage = 3
    }

    @MainActor
    private func restoreNormal() async {
        guard ble.isAuthenticated else { return }
        if ble.selectedScene != 1 { _ = await ble.setScene(1) }
        if ble.usbALowCurrent == true { _ = await ble.setBool(0x0F, value: false) }
    }
}
