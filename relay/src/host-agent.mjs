import crypto from 'node:crypto';
import fs from 'node:fs';
import net from 'node:net';
import path from 'node:path';
import { WebSocket } from 'ws';

/**
 * RVNC Host Agent — runs on the target Windows/Linux/macOS computer.
 *
 * Maintains an outbound WebSocket connection to the RVNC Relay Server
 * (so no router port-forwarding is required) and bridges incoming Viewer
 * sessions directly to the local VNC server (e.g., RealVNC / TightVNC / x11vnc).
 */
export function startHostAgent({
  relayUrl = process.env.RELAY_URL || 'ws://127.0.0.1:8080/ws',
  vncHost = process.env.VNC_HOST || '127.0.0.1',
  vncPort = Number(process.env.VNC_PORT || 5900),
  roomId = process.env.ROOM_ID || loadOrCreateRoomId(),
  secret = process.env.RELAY_SECRET || '',
  autoReconnect = true,
  onRegistered,
} = {}) {
  const cleanRoom = String(roomId).replace(/[^a-zA-Z0-9_]/g, '');
  let ws = null;
  let localTcp = null;
  let stopped = false;
  let reconnectTimer = null;
  let attempt = 0;

  function buildUri() {
    const u = new URL(relayUrl);
    u.searchParams.set('role', 'host');
    u.searchParams.set('room', cleanRoom);
    if (secret) u.searchParams.set('secret', secret);
    return u.toString();
  }

  function closeLocalTcp() {
    if (localTcp) {
      try {
        localTcp.destroy();
      } catch {}
      localTcp = null;
    }
  }

  function connectRelay() {
    if (stopped) return;
    const uri = buildUri();
    ws = new WebSocket(uri);

    ws.on('open', () => {
      attempt = 0;
    });

    ws.on('message', (data, isBinary) => {
      if (!isBinary) {
        try {
          const msg = JSON.parse(data.toString('utf8'));
          if (msg.type === 'registered') {
            onRegistered?.(cleanRoom);
          } else if (msg.type === 'viewer_joined') {
            openLocalVncBridge();
          } else if (msg.type === 'viewer_disconnected') {
            closeLocalTcp();
          }
        } catch {}
        return;
      }

      // Forward binary RFB data Viewer -> local VNC TCP socket
      if (localTcp && !localTcp.destroyed) {
        localTcp.write(data);
      }
    });

    ws.on('close', () => {
      closeLocalTcp();
      if (!stopped && autoReconnect) {
        const delayMs = Math.min(15_000, 1000 * Math.pow(2, attempt++));
        reconnectTimer = setTimeout(connectRelay, delayMs);
      }
    });

    ws.on('error', () => {
      // Handled by 'close'
    });
  }

  function openLocalVncBridge() {
    closeLocalTcp();

    // Buffer any early bytes (e.g. "RFB 003.008\n") until after host_ready is sent
    let readySent = false;
    const earlyChunks = [];

    const tcp = net.createConnection({ host: vncHost, port: vncPort });
    tcp.setNoDelay(true);
    localTcp = tcp;

    tcp.on('connect', () => {
      if (ws && ws.readyState === WebSocket.OPEN) {
        ws.send(JSON.stringify({ type: 'host_ready' }));
        readySent = true;
        for (const chunk of earlyChunks) {
          ws.send(chunk, { binary: true });
        }
        earlyChunks.length = 0;
      }
    });

    tcp.on('data', (chunk) => {
      if (!ws || ws.readyState !== WebSocket.OPEN) return;
      if (!readySent) {
        earlyChunks.push(chunk);
      } else {
        ws.send(chunk, { binary: true });
      }
    });

    tcp.on('error', (err) => {
      if (ws && ws.readyState === WebSocket.OPEN && !readySent) {
        ws.send(
          JSON.stringify({
            type: 'error',
            message: `Không thể kết nối VNC cục bộ ${vncHost}:${vncPort} (${err.message})`,
          }),
        );
      }
      closeLocalTcp();
    });

    tcp.on('close', () => {
      if (localTcp === tcp) {
        localTcp = null;
      }
    });
  }

  connectRelay();

  return {
    roomId: cleanRoom,
    async stop() {
      stopped = true;
      if (reconnectTimer) clearTimeout(reconnectTimer);
      closeLocalTcp();
      if (ws) {
        const closing = ws;
        ws = null;
        await new Promise((resolve) => {
          if (closing.readyState === WebSocket.CLOSED) return resolve();
          closing.once('close', resolve);
          closing.close();
        });
      }
    },
  };
}

function loadOrCreateRoomId() {
  const cfgPath = path.resolve(process.cwd(), '.rvnc-host-config.json');
  try {
    if (fs.existsSync(cfgPath)) {
      const parsed = JSON.parse(fs.readFileSync(cfgPath, 'utf8'));
      if (parsed?.roomId) return String(parsed.roomId);
    }
  } catch {}
  const num = crypto.randomInt(100_000_000, 999_999_999).toString();
  try {
    fs.writeFileSync(cfgPath, JSON.stringify({ roomId: num }, null, 2));
  } catch {}
  return num;
}

function formatRoomId(id) {
  return id.length === 9 ? `${id.slice(0, 3)}-${id.slice(3, 6)}-${id.slice(6)}` : id;
}

function parseCliArgs(argv) {
  const opts = {};
  for (let i = 0; i < argv.length; i++) {
    const arg = argv[i];
    if (arg === '--relay' && argv[i + 1]) opts.relayUrl = argv[++i];
    else if (arg === '--vnc' && argv[i + 1]) {
      const [h, p] = argv[++i].split(':');
      opts.vncHost = h || '127.0.0.1';
      opts.vncPort = Number(p || 5900);
    } else if (arg === '--room' && argv[i + 1]) opts.roomId = argv[++i];
    else if (arg === '--secret' && argv[i + 1]) opts.secret = argv[++i];
  }
  return opts;
}

const isMain = process.argv[1] && new URL(import.meta.url).pathname === process.argv[1];
if (isMain) {
  const cli = parseCliArgs(process.argv.slice(2));
  const agent = startHostAgent({
    ...cli,
    onRegistered(id) {
      console.log('===============================================');
      console.log('  RVNC Host Agent đã sẵn sàng kết nối Internet ');
      console.log(`  Mã phòng Relay ID : ${formatRoomId(id)}`);
      console.log(`  VNC cục bộ        : ${cli.vncHost || '127.0.0.1'}:${cli.vncPort || 5900}`);
      console.log(`  Relay Server      : ${cli.relayUrl || process.env.RELAY_URL || 'ws://127.0.0.1:8080/ws'}`);
      console.log('===============================================');
    },
  });
  process.on('SIGINT', async () => {
    await agent.stop();
    process.exit(0);
  });
}
