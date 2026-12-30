import http from 'node:http';
import { WebSocketServer, WebSocket } from 'ws';

/**
 * RVNC WebSocket Binary Relay Server.
 *
 * Bridges a Host Agent (running beside a VNC server behind NAT) and an Android
 * RVNC Viewer client over WSS/WS using a 9-digit Room ID and optional Access Code.
 * All RFB authentication (DES password) and pixel traffic flows end-to-end as raw
 * binary WebSocket frames after a lightweight JSON pairing handshake.
 */
export function createRelayServer({
  port = Number(process.env.PORT || 8080),
  host = process.env.HOST || '0.0.0.0',
  heartbeatMs = 25_000,
} = {}) {
  /** @type {Map<string, { hostWs: WebSocket, viewerWs: WebSocket | null, secret: string, createdAt: string, streaming: boolean }>} */
  const rooms = new Map();

  const httpServer = http.createServer((req, res) => {
    const url = new URL(req.url || '/', `http://${req.headers.host || 'localhost'}`);

    if (url.pathname === '/health') {
      res.writeHead(200, { 'content-type': 'application/json; charset=utf-8' });
      res.end(
        JSON.stringify({
          ok: true,
          service: 'rvnc-relay',
          activeRooms: rooms.size,
          uptimeSec: Math.round(process.uptime()),
        }),
      );
      return;
    }

    if (url.pathname.startsWith('/api/rooms/')) {
      const roomId = sanitizeRoomId(url.pathname.slice('/api/rooms/'.length));
      const room = rooms.get(roomId);
      res.writeHead(200, { 'content-type': 'application/json; charset=utf-8' });
      res.end(
        JSON.stringify({
          room: roomId,
          online: Boolean(room),
          busy: Boolean(room?.viewerWs),
          requiresSecret: Boolean(room?.secret),
        }),
      );
      return;
    }

    res.writeHead(200, { 'content-type': 'text/plain; charset=utf-8' });
    res.end('RVNC Relay Server is running. Connect via WebSocket at /ws\n');
  });

  const wss = new WebSocketServer({ noServer: true, maxPayload: 32 * 1024 * 1024 });

  httpServer.on('upgrade', (req, socket, head) => {
    const url = new URL(req.url || '/', `http://${req.headers.host || 'localhost'}`);
    if (url.pathname !== '/ws' && url.pathname !== '/') {
      socket.write('HTTP/1.1 404 Not Found\r\n\r\n');
      socket.destroy();
      return;
    }
    wss.handleUpgrade(req, socket, head, (ws) => {
      wss.emit('connection', ws, req, url);
    });
  });

  wss.on('connection', (ws, _req, url) => {
    const role = (url.searchParams.get('role') || '').toLowerCase();
    const roomId = sanitizeRoomId(url.searchParams.get('room') || '');
    const secret = (url.searchParams.get('secret') || '').trim();

    ws.isAlive = true;
    ws.on('pong', () => {
      ws.isAlive = true;
    });

    if (!roomId) {
      sendJson(ws, { type: 'error', message: 'Thiếu mã phòng Relay (room).' });
      ws.close(1008, 'Missing room');
      return;
    }

    if (role === 'host') {
      handleHostConnection(ws, roomId, secret);
    } else if (role === 'viewer') {
      handleViewerConnection(ws, roomId, secret);
    } else {
      sendJson(ws, { type: 'error', message: 'Vai trò kết nối không hợp lệ (role=host|viewer).' });
      ws.close(1008, 'Invalid role');
    }
  });

  function handleHostConnection(ws, roomId, secret) {
    const existing = rooms.get(roomId);
    if (existing) {
      if (existing.viewerWs && existing.viewerWs.readyState === WebSocket.OPEN) {
        sendJson(existing.viewerWs, { type: 'peer_disconnected' });
        existing.viewerWs.close(1000, 'Host replaced');
      }
      if (existing.hostWs.readyState === WebSocket.OPEN) {
        existing.hostWs.close(1000, 'Replaced by new host session');
      }
    }

    const room = {
      hostWs: ws,
      viewerWs: null,
      secret,
      createdAt: new Date().toISOString(),
      streaming: false,
    };
    rooms.set(roomId, room);
    sendJson(ws, { type: 'registered', room: roomId });

    ws.on('message', (data, isBinary) => {
      if (!isBinary) {
        // Control message from Host Agent
        try {
          const msg = JSON.parse(data.toString('utf8'));
          if (msg.type === 'host_ready' && room.viewerWs) {
            room.streaming = true;
            sendJson(room.viewerWs, { type: 'ready', room: roomId });
          } else if (msg.type === 'error' && room.viewerWs) {
            sendJson(room.viewerWs, {
              type: 'error',
              message: msg.message || 'Máy đích không kết nối được VNC Server cục bộ.',
            });
            room.viewerWs.close(1011, 'Host VNC error');
            room.viewerWs = null;
            room.streaming = false;
          }
        } catch {
          // Ignore malformed control frame
        }
        return;
      }

      // Binary RFB traffic Host -> Viewer
      if (room.streaming && room.viewerWs && room.viewerWs.readyState === WebSocket.OPEN) {
        room.viewerWs.send(data, { binary: true });
      }
    });

    ws.on('close', () => {
      if (rooms.get(roomId)?.hostWs === ws) {
        if (room.viewerWs && room.viewerWs.readyState === WebSocket.OPEN) {
          sendJson(room.viewerWs, { type: 'peer_disconnected' });
          room.viewerWs.close(1000, 'Host disconnected');
        }
        rooms.delete(roomId);
      }
    });
  }

  function handleViewerConnection(ws, roomId, secret) {
    const room = rooms.get(roomId);
    if (!room || room.hostWs.readyState !== WebSocket.OPEN) {
      sendJson(ws, {
        type: 'error',
        message: `Máy đích với mã phòng ${roomId} hiện đang ngoại tuyến.`,
      });
      ws.close(1008, 'Host offline');
      return;
    }

    if (room.secret && room.secret !== secret) {
      sendJson(ws, {
        type: 'error',
        message: 'Mã truy cập Relay không đúng.',
      });
      ws.close(1008, 'Invalid secret');
      return;
    }

    if (room.viewerWs && room.viewerWs.readyState === WebSocket.OPEN) {
      sendJson(ws, {
        type: 'error',
        message: 'Phòng này đang có thiết bị khác điều khiển.',
      });
      ws.close(1008, 'Room busy');
      return;
    }

    room.viewerWs = ws;
    room.streaming = false;
    sendJson(room.hostWs, { type: 'viewer_joined', room: roomId });

    ws.on('message', (data, isBinary) => {
      if (!isBinary) return;
      // Binary RFB traffic Viewer -> Host
      if (room.streaming && room.hostWs.readyState === WebSocket.OPEN) {
        room.hostWs.send(data, { binary: true });
      }
    });

    ws.on('close', () => {
      if (room.viewerWs === ws) {
        room.viewerWs = null;
        room.streaming = false;
        if (room.hostWs.readyState === WebSocket.OPEN) {
          sendJson(room.hostWs, { type: 'viewer_disconnected', room: roomId });
        }
      }
    });
  }

  const heartbeat = setInterval(() => {
    for (const ws of wss.clients) {
      if (ws.isAlive === false) {
        ws.terminate();
        continue;
      }
      ws.isAlive = false;
      ws.ping();
    }
  }, heartbeatMs);

  return {
    httpServer,
    wss,
    rooms,
    async start() {
      await new Promise((resolve) => httpServer.listen(port, host, resolve));
      const addr = httpServer.address();
      return typeof addr === 'object' && addr ? addr.port : port;
    },
    async stop() {
      clearInterval(heartbeat);
      for (const ws of wss.clients) {
        ws.terminate();
      }
      await new Promise((resolve) => wss.close(() => httpServer.close(resolve)));
    },
  };
}

function sanitizeRoomId(raw) {
  return String(raw || '').replace(/[^a-zA-Z0-9_]/g, '');
}

function sendJson(ws, payload) {
  if (ws.readyState === WebSocket.OPEN) {
    ws.send(JSON.stringify(payload));
  }
}

// Run directly as CLI when invoked via `node src/relay-server.mjs`
const isMain = process.argv[1] && new URL(import.meta.url).pathname === process.argv[1];
if (isMain) {
  const server = createRelayServer();
  const actualPort = await server.start();
  console.log(`[RVNC Relay] Đang chạy tại ws://0.0.0.0:${actualPort}/ws`);
  console.log(`[RVNC Relay] Kiểm tra sức khỏe tại http://0.0.0.0:${actualPort}/health`);
}
