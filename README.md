# HP Viewer (Android Flutter + Internet Relay)

Ứng dụng điều khiển máy tính từ xa cho **Android (Flutter)** được xây dựng theo trải nghiệm của **RealVNC / RVNC Viewer**, hỗ trợ đồng thời **kết nối trực tiếp VNC/RFB qua IP/LAN**, **kết nối qua Internet không cần mở port bằng Relay + Host Agent**, và **máy chủ RFB mô phỏng (Demo)** tích hợp sẵn ngay trong app.

## Bắt đầu nhanh

1. Máy tính: cài một VNC Server (RealVNC, TightVNC, UltraVNC, TigerVNC) và đặt mật khẩu.
2. Điện thoại: mở HP Viewer, bấm **Quét Wi-Fi** rồi chọn máy, hoặc gõ thẳng địa chỉ vào ô tìm kiếm.
3. Nhập mật khẩu một lần. Kết nối thành công thì máy mới được lưu; lần sau chỉ cần chạm vào ảnh màn hình.

Ô tìm kiếm nhận các dạng địa chỉ: `192.168.1.25`, `192.168.1.25::5901` (cổng), `192.168.1.25:1` (số màn hình), tên máy, `[fe80::1]::5900` (IPv6), mã Relay `482-915-307`.

## Thao tác trong phiên điều khiển

| Thao tác | Bàn di chuột | Chạm trực tiếp |
|---|---|---|
| Vuốt 1 ngón | Di con trỏ (vuốt nhanh đi xa hơn) | Kéo thả |
| Chạm | Nhấp trái tại con trỏ | Nhấp trái tại chỗ chạm |
| Chạm 2 lần | Nhấp đúp | Nhấp đúp |
| Giữ rồi thả | Nhấp phải | Nhấp phải |
| Giữ rồi kéo, hoặc chạm rồi kéo | Kéo thả | Kéo thả |
| Chạm 2 ngón | Nhấp phải | Nhấp phải |
| Vuốt 2 ngón | Cuộn trang | Cuộn trang, hoặc di hình khi đang phóng to |
| Chụm 2 ngón | Phóng to, thu nhỏ quanh con trỏ | Phóng to, thu nhỏ quanh ngón tay |

Điện thoại cầm dọc có vùng bàn di riêng dưới hình. Xoay ngang thì hình chiếm gần hết màn hình, thanh công cụ nằm bên trái và ẩn được.

## Tính năng chính

- **Hình ảnh**
  - Mặc định màu đủ 32-bit. Chế độ `Tự động` chỉ hạ xuống 16-bit khi đường truyền dưới khoảng 3 Mbps và tự lên lại khi trên 8 Mbps.
  - `Điểm ảnh 1:1` hiển thị đúng một điểm ảnh máy tính trên một điểm ảnh điện thoại.
  - `Khớp độ phân giải với màn hình này` đổi cỡ màn hình máy tính theo khung đang xem (cần VNC Server hỗ trợ `ExtendedDesktopSize`, ví dụ TigerVNC).
- **Độ mượt**
  - Nhận dữ liệu, giải nén và giải mã chạy ở isolate riêng, không chặn giao diện.
  - Chỉ nạp vùng hình thay đổi lên GPU và chỉ xin khung mới khi khung trước đã được vẽ.
  - Tự chọn tần số quét cao nhất của màn hình. Mất mạng thì giữ hình cũ và tự kết nối lại.
- **Bàn phím**: gõ tiếng Việt bằng Telex/VNI của điện thoại, bàn phím rời, bảng phím tắt (`Ctrl`, `Alt`, `Shift`, `Win` giữ trạng thái, `Ctrl+Alt+Del`, `F1` đến `F12`...). Gõ chữ có dấu cần VNC Server nhận ký tự Unicode.
- **Sao chép 2 chiều**, chụp màn hình vào thư viện ảnh, chế độ Chỉ xem.
- **Kết nối**
  - Trực tiếp qua IP/LAN, hoặc qua Internet bằng Relay và Host Agent, không cần mở cổng router.
  - RFB 3.3 / 3.7 / 3.8, xác thực VNC (DES, RFC 6143) hoặc không mật khẩu; nén `ZRLE`, `Zlib`, `Hextile`, `RRE`, `CopyRect`, `Raw`.
- **Máy tính dùng thử** chạy ngay trong ứng dụng, không cần mạng.

### Lưu ý bảo mật

- Giao thức VNC gốc không mã hóa hình ảnh và phím bấm. Ngoài mạng nội bộ, hãy dùng VPN hoặc Relay qua `wss://`.
- Mật khẩu đã lưu nằm dạng chữ thường trong bộ nhớ riêng của ứng dụng. Bỏ chọn **Nhớ mật khẩu** trên máy dùng chung.
- VNC Server thường tạm khóa địa chỉ IP sau vài lần sai mật khẩu. Khi đó cần chờ ít phút rồi thử lại.

## Cấu trúc mã nguồn

```text
rvnc-viewer/
├── app/                     # Ứng dụng Android HP Viewer (Flutter 3 / Dart 3)
│   ├── lib/
│   │   ├── data/
│   │   │   ├── repositories/
│   │   │   └── services/     # Quét mạng LAN, lưu trữ, kênh Android
│   │   │       └── rfb/      # Phiên RFB trên isolate, giải mã, TCP/WebSocket, máy dùng thử
│   │   ├── domain/           # Địa chỉ kết nối, mô hình dữ liệu
│   │   └── ui/features/      # address_book, viewer, settings
│   └── test/                 # Giao thức, phiên, cử chỉ, giao diện
├── relay/                   # Bộ Relay Server & Host Agent (Node.js >= 20)
│   ├── src/relay-server.mjs
│   ├── src/host-agent.mjs
│   ├── Dockerfile
│   └── docker-compose.yml
└── .github/workflows/       # CI tự động kiểm thử và build APK Android
```

## Build & Cài đặt ứng dụng Android

```bash
cd app
flutter pub get
dart analyze
flutter test
flutter build apk --release
```

Tệp APK sau khi build nằm tại:
`app/build/app/outputs/flutter-apk/app-release.apk`

## Triển khai chế độ Relay qua Internet

### 1. Chạy Relay Server (trên VPS / Render / Fly.io / Docker)

```bash
cd relay
npm install
PORT=8080 npm run start:relay
# Hoặc dùng Docker:
docker compose up -d
```

### 2. Chạy Host Agent trên máy tính đích (Windows / Linux / macOS)

Cài một VNC Server bất kỳ (RealVNC Server, TightVNC, TigerVNC, x11vnc) lắng nghe cổng `5900`, sau đó chạy:

```bash
cd relay
npm install
node src/host-agent.mjs \
  --relay wss://relay.tenmien.com/ws \
  --vnc 127.0.0.1:5900 \
  --secret mat-ma-phong-tuy-chon
```

Host Agent sẽ in ra **Mã phòng Relay 9 số** (ví dụ `482-915-307`). Nhập mã này vào **HP Viewer** trên điện thoại Android để kết nối từ mọi nơi qua 4G/5G/Wi-Fi.
