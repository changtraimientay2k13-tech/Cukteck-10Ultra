# Cuktech10u — iPhone 1.0

Bản iOS (SwiftUI + CoreBluetooth) làm theo app Android 3.9: 100% tiếng Việt,
4 cổng màu 2 trên 2 dưới, tổng công suất, 4 ô chế độ sạc bằng nhau,
nút KẾT NỐI da cam tích hợp ngắt kết nối (sáng = Đã kết nối xanh,
tối = Chưa kết nối), chạm cổng để hẹn giờ, màn hình củ sạc,
sạc nhỏ giọt cổng A bằng công tắc + giờ/phút, dòng hỗ trợ 0977.06.46.47,
chỉ hiện Phiên bản và Đăng xuất.

Giao thức Bluetooth chuyển từ mã Android: dịch vụ FE95, chào a4,
đăng nhập bằng token 12 byte (HKDF-SHA256 + HMAC), dữ liệu MIOT mã hoá
AES-CCM. Token dán tay (24 ký tự hex), lưu trong Keychain trên iPhone.
Bản 1.0 chưa có đăng nhập Xiaomi/gắn củ sạc trên iOS — cần mã token có sẵn.
Không có cập nhật firmware.

## Vì sao chưa có file IPA cài ngay

Máy làm việc này là Linux, không có Xcode/Swift nên không biên dịch được
file IPA thật. File IPA cũng bắt buộc phải ký mới cài lên iPhone:
IPA chưa ký không cài trực tiếp được.

## Cách ra file IPA

1. **Có máy Mac:** mở `Cuktech10u.xcodeproj` bằng Xcode, chọn team
   Apple ID của anh ở Signing & Capabilities, cắm iPhone, bấm Run.
   Apple ID miễn phí cài được nhưng app hết hạn sau 7 ngày;
   Apple Developer (99 USD/năm) thì lâu hơn/TestFlight.
2. **Không có Mac:** đưa thư mục này lên GitHub rồi chạy workflow
   `.github/workflows/main.yml` (hoặc đẩy tag `v*`): nó build trên máy Mac
   của GitHub và tự tạo Release kèm file `Cuktech10u-unsigned.ipa` để tải về.
   File này chưa ký: dùng AltStore hoặc Sideloadly trên máy tính
   ký bằng Apple ID của anh rồi cài lên iPhone (miễn phí hết hạn 7 ngày,
   phải ký lại; AltStore tự gia hạn khi cùng Wi-Fi).
3. Mở app lần đầu: cho phép Bluetooth, dán mã token, đóng Xiaomi Home
   (củ sạc chỉ nhận một kết nối Bluetooth), bấm KẾT NỐI màu da cam.

## Giới hạn thật

- Chưa test trên iPhone/củ sạc thật; giao thức chuyển nguyên từ bản
  Android đã chạy, nhưng iOS có thể khác ở MTU/thời gian chờ.
- Chưa đăng nhập Xiaomi trên iOS; không có token thì chưa kết nối được.
- iOS 16 trở lên.

Mã nguồn gốc Android theo giấy phép Apache-2.0 (xem LICENSE/NOTICE).
