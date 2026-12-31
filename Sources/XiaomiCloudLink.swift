import Foundation
import SwiftUI

struct XiaomiCloudDevice: Decodable, Identifiable {
    let id: String
    let name: String
    let model: String
    let mac: String
    let token: String
}

private struct XiaomiQRStartResponse: Decodable {
    let login_url: String
    let poll_url: String
    let cookies: [String: String]
    let agent: String
    let expires_in: Int
}

private struct XiaomiQRPollResponse: Decodable {
    let status: String
    let cookies: [String: String]?
    let session: XiaomiCloudSession?
}

private struct XiaomiCloudSession: Codable {
    let userId: String
    let ssecurity: String
    let serviceToken: String
    let agent: String
}

private struct XiaomiDeviceListResponse: Decodable {
    let devices: [XiaomiCloudDevice]
}

@MainActor
final class XiaomiCloudLink: ObservableObject {
    @Published private(set) var loginURL: URL?
    @Published private(set) var devices: [XiaomiCloudDevice] = []
    @Published private(set) var isBusy = false
    @Published private(set) var isAuthenticated = false
    @Published var status = "Đăng nhập Mi Home để lấy Token tự động."

    private let baseURL = URL(string: "https://cuktech-mi-home-link-git-feature-xiaomi-cloud-06c8bb-gpt-62-sol.vercel.app")!
    private var pollURL: String?
    private var cookies: [String: String] = [:]
    private var agent = ""
    private var session: XiaomiCloudSession?

    func startLogin() async {
        guard !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        do {
            let url = URL(string: "/api/xiaomi/qr/start", relativeTo: baseURL)!.absoluteURL
            var request = URLRequest(url: url)
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = Data("{}".utf8)
            let (data, response) = try await URLSession.shared.data(for: request)
            try validate(response, data: data)
            let result = try JSONDecoder().decode(XiaomiQRStartResponse.self, from: data)
            guard let login = URL(string: result.login_url) else {
                throw XiaomiLinkError.invalidResponse
            }
            loginURL = login
            pollURL = result.poll_url
            cookies = result.cookies
            agent = result.agent
            session = nil
            devices = []
            isAuthenticated = false
            status = "Mở trang Xiaomi, đăng nhập và xác nhận tài khoản. Sau đó quay lại đây."
        } catch {
            status = error.localizedDescription
        }
    }

    func checkLogin(region: String) async {
        guard !isBusy, let pollURL else {
            if pollURL == nil { status = "Hãy tạo phiên đăng nhập mới trước." }
            return
        }
        isBusy = true
        defer { isBusy = false }
        do {
            guard let url = URL(string: pollURL) else { throw XiaomiLinkError.invalidResponse }
            var request = URLRequest(url: URL(string: "/api/xiaomi/qr/poll", relativeTo: baseURL)!.absoluteURL)
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: [
                "poll_url": url.absoluteString,
                "cookies": cookies,
                "agent": agent
            ])
            let (data, response) = try await URLSession.shared.data(for: request)
            try validate(response, data: data)
            let result = try JSONDecoder().decode(XiaomiQRPollResponse.self, from: data)
            if let updated = result.cookies { cookies = updated }
            guard result.status == "authenticated", let session = result.session else {
                status = "Chưa xác nhận đăng nhập. Nếu vừa đăng nhập xong, hãy kiểm tra lại."
                return
            }
            self.session = session
            isAuthenticated = true
            status = "Đăng nhập Xiaomi thành công. Đang tìm thiết bị trong vùng \(region.uppercased())…"
            await fetchDevices(region: region)
        } catch {
            status = error.localizedDescription
        }
    }

    func fetchDevices(region: String) async {
        guard !isBusy, let session else { return }
        isBusy = true
        defer { isBusy = false }
        do {
            var request = URLRequest(url: URL(string: "/api/xiaomi/devices", relativeTo: baseURL)!.absoluteURL)
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONEncoder().encode(DeviceRequest(session: session, region: region))
            let (data, response) = try await URLSession.shared.data(for: request)
            try validate(response, data: data)
            let result = try JSONDecoder().decode(XiaomiDeviceListResponse.self, from: data)
            devices = result.devices
            status = devices.isEmpty
                ? "Không tìm thấy thiết bị có Token 24 ký tự ở vùng này. Hãy thử vùng Mi Home khác."
                : "Tìm thấy \(devices.count) thiết bị có Token. Chọn đúng CUKTECH 10 ULTRA."
        } catch {
            status = error.localizedDescription
        }
    }

    func save(_ device: XiaomiCloudDevice, to ble: BLEManager) {
        ble.saveToken(hex: device.token)
        if ble.hasToken {
            status = "Đã lưu Token của \(device.name) an toàn trong Keychain iPhone này."
        }
    }

    private func validate(_ response: URLResponse, data: Data) throws {
        guard let http = response as? HTTPURLResponse else { throw XiaomiLinkError.invalidResponse }
        guard (200...299).contains(http.statusCode) else {
            let body = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
            let detail = body?["detail"] as? String
            throw XiaomiLinkError.server(detail ?? "Máy chủ liên kết Xiaomi trả lỗi (\(http.statusCode)).")
        }
    }

    private struct DeviceRequest: Encodable {
        let session: XiaomiCloudSession
        let region: String
    }
}

private enum XiaomiLinkError: LocalizedError {
    case invalidResponse
    case server(String)

    var errorDescription: String? {
        switch self {
        case .invalidResponse: return "Phản hồi từ máy chủ Xiaomi không hợp lệ."
        case .server(let message): return message
        }
    }
}
