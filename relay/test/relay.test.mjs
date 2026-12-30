import assert from 'node:assert/strict';
import net from 'node:net';
import test from 'node:test';
import { WebSocket } from 'ws';

import { startHostAgent } from '../src/host-agent.mjs';
import { createRelayServer } from '../src/relay-server.mjs';

test('Relay Server bridges Host Agent and Viewer binary RFB traffic end-to-end', async () => {
  // 1. Start a mock local VNC TCP server
  let receivedFromViewer = Buffer.alloc(0);
  const vncServer = net.createServer((socket) => {
    socket.write(Buffer.from('RFB 003.008\n', 'latin1'));
    socket.on('data', (chunk) => {
      receivedFromViewer = Buffer.concat([receivedFromViewer, chunk]);
      // Echo back confirmation bytes
      if (receivedFromViewer.toString('latin1') === 'RFB 003.008\n') {
        socket.write(Buffer.from([1, 2]));
      }
    });
  });
  await new Promise((resolve) => vncServer.listen(0, '127.0.0.1', resolve));
  const vncPort = vncServer.address().port;

  // 2. Start Relay Server on ephemeral port
  const relay = createRelayServer({ port: 0, host: '127.0.0.1' });
  const relayPort = await relay.start();
  const relayUrl = `ws://127.0.0.1:${relayPort}/ws`;

  // 3. Start Host Agent targeting mock local VNC
  let registeredResolve;
  const registeredPromise = new Promise((r) => (registeredResolve = r));
  const host = startHostAgent({
    relayUrl,
    vncHost: '127.0.0.1',
    vncPort,
    roomId: '482915307',
    secret: 'topsecret',
    autoReconnect: false,
    onRegistered: registeredResolve,
  });

  try {
    const room = await registeredPromise;
    assert.equal(room, '482915307');

    // Verify /health and /api/rooms/:id
    const statusRes = await fetch(`http://127.0.0.1:${relayPort}/api/rooms/482915307`);
    const statusJson = await statusRes.json();
    assert.equal(statusJson.online, true);
    assert.equal(statusJson.requiresSecret, true);
    assert.equal(statusJson.busy, false);

    // 4. Reject viewer with wrong secret
    const badWs = new WebSocket(`${relayUrl}?role=viewer&room=482915307&secret=wrong`);
    const badMsg = await new Promise((resolve) => {
      badWs.once('message', (d) => resolve(JSON.parse(d.toString('utf8'))));
    });
    assert.equal(badMsg.type, 'error');

    // 5. Connect valid viewer and verify full RFB binary roundtrip
    const viewerWs = new WebSocket(`${relayUrl}?role=viewer&room=482915307&secret=topsecret`);
    const frames = [];
    let readyMsg = null;

    await new Promise((resolve, reject) => {
      viewerWs.on('error', reject);
      viewerWs.on('message', (data, isBinary) => {
        if (!isBinary) {
          const parsed = JSON.parse(data.toString('utf8'));
          if (parsed.type === 'ready') {
            readyMsg = parsed;
            viewerWs.send(Buffer.from('RFB 003.008\n', 'latin1'), { binary: true });
          }
          return;
        }
        frames.push(Buffer.from(data));
        const combined = Buffer.concat(frames);
        if (combined.length >= 14) {
          resolve();
        }
      });
    });

    assert.equal(readyMsg?.type, 'ready');
    const combined = Buffer.concat(frames);
    assert.equal(combined.subarray(0, 12).toString('latin1'), 'RFB 003.008\n');
    assert.deepEqual(Array.from(combined.subarray(12, 14)), [1, 2]);
    assert.equal(receivedFromViewer.toString('latin1'), 'RFB 003.008\n');

    viewerWs.close();
  } finally {
    await host.stop();
    await relay.stop();
    await new Promise((resolve) => vncServer.close(resolve));
  }
});
