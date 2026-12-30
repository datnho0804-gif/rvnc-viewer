# RVNC Relay Server & Host Agent

Bộ công cụ nhẹ (Node.js >= 20) giúp **RVNC Viewer** trên Android kết nối điều khiển máy tính đích qua Internet mà **không cần mở port modem/router (NAT traversal)**.

## Cơ chế hoạt động

```text
[Android RVNC Viewer] <-- WSS Binary --> [RVNC Relay Server] <-- WSS Binary --> [Host Agent] <-- TCP 5900 --> [VNC Server]
```

- Mọi dữ liệu RFB (bao gồm xác thực mật khẩu DES của VNC Server) được truyền nguyên vẹn dạng nhị phân giữa Viewer và VNC Server.
- Khuyến nghị đặt Relay Server sau reverse proxy HTTPS (Nginx / Caddy / Cloudflare / Render / Fly.io) để sử dụng `wss://` mã hóa TLS toàn trình.

## Chạy nhanh

```bash
npm install

# Kiểm thử tự động
npm test

# Chạy Relay Server
PORT=8080 npm run start:relay

# Chạy Host Agent trên máy đích
node src/host-agent.mjs --relay ws://127.0.0.1:8080/ws --vnc 127.0.0.1:5900 --secret 123456
```

## Endpoints HTTP của Relay Server

- `GET /health` — Kiểm tra tình trạng dịch vụ và số phòng đang online.
- `GET /api/rooms/:roomId` — Kiểm tra trạng thái online/bận của một mã phòng.
- `WS /ws?role=host|viewer&room=<id>&secret=<optional>` — Kênh ghép đôi và truyền RFB.
