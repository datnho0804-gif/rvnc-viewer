# HP Viewer (Android Flutter + Internet Relay)

Ứng dụng điều khiển máy tính từ xa cho **Android (Flutter)** được xây dựng theo trải nghiệm của **RealVNC / RVNC Viewer**, hỗ trợ đồng thời **kết nối trực tiếp VNC/RFB qua IP/LAN**, **kết nối qua Internet không cần mở port bằng Relay + Host Agent**, và **máy chủ RFB mô phỏng (Demo)** tích hợp sẵn ngay trong app.

## Tính năng chính

- **Bộ máy giao thức VNC/RFB 3.3 / 3.7 / 3.8 thuần Dart**:
  - Tương thích RealVNC Server, TightVNC, TigerVNC, UltraVNC, x11vnc, macOS Screen Sharing.
  - Xác thực **VNC Authentication (DES đảo bit chuẩn RFC 6143)** và không mật khẩu (`None`).
  - Hỗ trợ giải mã nhiều chuẩn nén: `ZRLE`, `Zlib` (luồng nén liên tục), `CopyRect`, `Hextile`, `RRE`, `Raw`, cùng pseudo-encoding `DesktopSize` (đổi độ phân giải động) và `Cursor`.
- **2 cơ chế kết nối linh hoạt**:
  - **Trực tiếp qua IP/LAN**: kết nối TCP cổng 5900 (hoặc số màn hình `:1` → `5901`).
  - **Qua Internet (Relay Server + Host Agent)**: đường hầm WebSocket nhị phân sử dụng mã phòng 9 số (VD: `482-915-307`) và mã truy cập tùy chọn, không cần cấu hình mở port router/NAT.
- **Sổ địa chỉ (Address Book)**:
  - Thanh **Kết nối nhanh** tự nhận diện `IP:Port`, `IP:display`, mã Relay 9 số hoặc từ khóa `demo`.
  - Phân nhóm, tìm kiếm tức thì, chuyển đổi dạng Lưới / Danh sách, tự động lưu **ảnh xem trước (thumbnail)** của lần kết nối gần nhất.
- **Điều khiển di động mượt mà**:
  - 2 chế độ: **Bàn di chuột (Touchpad)** (kéo di con trỏ, chạm trái, giữ kéo thả, thanh chuột nhanh) và **Chạm trực tiếp (Direct Touch)** (chạm trái, nhấn giữ chuột phải).
  - Thu phóng chụm 2 ngón (Pinch-to-Zoom), tỷ lệ `Vừa màn hình` / `1:1` / `Lấp đầy`.
  - **Bàn phím mềm** + **Thanh phím đặc biệt** (`Ctrl`, `Alt`, `Shift`, `Win` giữ trạng thái, `Ctrl+Alt+Del`, `Alt+Tab`, `Ctrl+C/V/Z`, `Alt+F4`, `Esc`, mũi tên, `F1–F12`).
- **Tiện ích phiên điều khiển**:
  - **Đồng bộ Clipboard 2 chiều** (tự động hoặc thủ công qua `ClientCutText` / `ServerCutText`).
  - **Chụp ảnh màn hình** lưu định dạng PNG.
  - **Tùy chỉnh chất lượng hình ảnh động** giữa phiên (`Tự động`, `Cao 32-bit`, `Trung bình 16-bit`, `Tiết kiệm 8-bit`) và **Chế độ Chỉ xem (View-only)**.
- **Máy chủ VNC mô phỏng (Demo RFB)** chạy TCP loopback thật trên `127.0.0.1` ngay trong điện thoại để kiểm thử toàn bộ thao tác ngay lần mở đầu tiên (mật khẩu mặc định: `demo`).

## Cấu trúc mã nguồn

```text
rvnc-viewer/
├── app/                     # Ứng dụng Android HP Viewer (Flutter 3 / Dart 3)
│   ├── lib/
│   │   ├── data/
│   │   │   ├── repositories/
│   │   │   └── services/rfb/ # DES Auth, RFB 3.8 Client, Decoders, TCP/WS Transports, Demo Server
│   │   ├── domain/models/
│   │   └── ui/features/      # Address Book, Remote Viewer, Settings & Relay Guide
│   └── test/                 # Unit test RFB/DES + Widget test UI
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
