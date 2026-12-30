import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:rvnc_viewer/data/repositories/connection_repository.dart';
import 'package:rvnc_viewer/data/services/rfb/demo_vnc_server.dart';
import 'package:rvnc_viewer/data/services/rfb/des_auth.dart';
import 'package:rvnc_viewer/data/services/rfb/rfb_client.dart';
import 'package:rvnc_viewer/data/services/rfb/rfb_protocol.dart';
import 'package:rvnc_viewer/data/services/rfb/rfb_transport.dart';
import 'package:rvnc_viewer/data/services/storage_service.dart';
import 'package:rvnc_viewer/domain/models/connection_models.dart';
import 'package:rvnc_viewer/ui/features/address_book/view_models/address_book_view_model.dart';
import 'package:shared_preferences/shared_preferences.dart';

String _hex(Uint8List bytes) =>
    bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join().toUpperCase();

Uint8List _fromHex(String hex) {
  final out = Uint8List(hex.length ~/ 2);
  for (var i = 0; i < out.length; i++) {
    out[i] = int.parse(hex.substring(i * 2, i * 2 + 2), radix: 16);
  }
  return out;
}

void main() {
  group('VncDesAuth (FIPS 46-3 & RFC 6143)', () {
    test('matches classic NIST/FIPS 46-3 DES block test vector', () {
      final key = _fromHex('133457799BBCDFF1');
      final plaintext = _fromHex('0123456789ABCDEF');
      final cipher = VncDesAuth.encryptBlock(plaintext, key);
      expect(_hex(cipher), '85E813540F0AB405');
    });

    test('reverses key byte bits per RFC 6143 VNC Authentication', () {
      expect(VncDesAuth.reverseByteBits(0x80), 0x01);
      expect(VncDesAuth.reverseByteBits(0xA5), 0xA5);
      expect(VncDesAuth.reverseByteBits(0x31), 0x8C); // ASCII '1' = 00110001 -> 10001100
      final key = VncDesAuth.deriveVncKey('1234');
      expect(key.length, 8);
      expect(key[0], 0x8C);
      expect(key[4], 0x00); // zero-padded
    });

    test('encrypts 16-byte RFB challenge deterministically', () {
      final challenge = _fromHex('00112233445566778899AABBCCDDEEFF');
      final r1 = VncDesAuth.encryptVncChallenge(challenge, 'demo');
      final r2 = VncDesAuth.encryptVncChallenge(challenge, 'demo');
      final r3 = VncDesAuth.encryptVncChallenge(challenge, 'other');
      expect(r1.length, 16);
      expect(r1, equals(r2));
      expect(r1, isNot(equals(r3)));
    });
  });

  group('WebSocketRelayRfbTransport URI builder', () {
    test('normalizes https/http/bare URLs and cleans Room ID dashes', () {
      final u1 = WebSocketRelayRfbTransport.buildRelayUri(
        serverUrl: 'https://relay.hopphat.vn',
        roomId: '482-915-307',
        accessCode: 'abc',
      );
      expect(u1.scheme, 'wss');
      expect(u1.path, '/ws');
      expect(u1.queryParameters['role'], 'viewer');
      expect(u1.queryParameters['room'], '482915307');
      expect(u1.queryParameters['secret'], 'abc');

      final u2 = WebSocketRelayRfbTransport.buildRelayUri(
        serverUrl: 'http://192.168.1.10:8080/ws',
        roomId: '123456789',
      );
      expect(u2.scheme, 'ws');
      expect(u2.port, 8080);
      expect(u2.queryParameters.containsKey('secret'), isFalse);
    });
  });

  group('End-to-End RFB 3.8 Session over TCP Loopback (DemoVncServer <-> RfbClient)', () {
    late DemoVncServer server;
    late int port;

    setUp(() async {
      server = DemoVncServer(password: 'demo');
      port = await server.start();
    });

    tearDown(() async {
      await server.stop();
    });

    test('rejects invalid DES password cleanly', () async {
      final transport = await DirectTcpRfbTransport.connect('127.0.0.1', port);
      final client = RfbClient();
      await expectLater(
        () => client.connect(transport: transport, password: 'wrong-password'),
        throwsA(isA<RfbException>()),
      );
      await client.disconnect(notify: false);
    });

    test(
      'completes DES auth, decodes Zlib frames, switches quality, handles clipboard, bell, and resize',
      () async {
        final firstFrame = Completer<void>();
        final clipboardCompleter = Completer<String>();
        final bellCompleter = Completer<void>();
        final resizeCompleter = Completer<List<int>>();

        var frameCount = 0;
        final client = RfbClient(
          onFramebufferUpdated: (rgba, w, h) {
            frameCount++;
            if (!firstFrame.isCompleted && rgba.any((b) => b != 0)) {
              firstFrame.complete();
            }
          },
          onServerClipboard: (text) {
            if (!clipboardCompleter.isCompleted) {
              clipboardCompleter.complete(text);
            }
          },
          onBell: () {
            if (!bellCompleter.isCompleted) bellCompleter.complete();
          },
          onDesktopResized: (w, h) {
            if (!resizeCompleter.isCompleted) {
              resizeCompleter.complete(<int>[w, h]);
            }
          },
        );

        final transport =
            await DirectTcpRfbTransport.connect('127.0.0.1', port);
        final stats = await client.connect(
          transport: transport,
          password: 'demo',
          quality: QualityPreset.high,
        );

        expect(stats.width, 960);
        expect(stats.height, 540);
        expect(stats.desktopName, contains('HP Viewer Demo'));

        await firstFrame.future.timeout(const Duration(seconds: 5));
        expect(frameCount, greaterThanOrEqualTo(1));

        // 1. Switch quality dynamically mid-session (32-bit -> 16-bit -> 8-bit)
        await client.setQualityPreset(QualityPreset.medium);
        await Future<void>.delayed(const Duration(milliseconds: 120));
        await client.setQualityPreset(QualityPreset.low);
        await Future<void>.delayed(const Duration(milliseconds: 120));

        // 2. Send text, Ctrl+Alt+Del, Escape, and ClientCutText clipboard
        client.sendText('Hello HP Viewer');
        client.sendKeyCombo(const <int>[
          RfbKeySyms.controlL,
          RfbKeySyms.altL,
          RfbKeySyms.delete,
        ]);
        client.sendKeyTap(RfbKeySyms.escape);
        client.sendClipboard('Du lieu Clipboard tu dien thoai');

        // 3. Click "Gui Clipboard ve dien thoai" button inside Demo Control Window
        // Control window is at x=516, y=54; button 0 at rx=20, ry=58 -> center ~(620, 134)
        client.sendPointerEvent(620, 134, RfbConstants.buttonLeft);
        client.sendPointerEvent(620, 134, 0);
        final remoteClip =
            await clipboardCompleter.future.timeout(const Duration(seconds: 5));
        expect(remoteClip, contains('Demo HP Viewer'));

        // 4. Click "Gui tin hieu chuong (RFB Bell)" -> center ~(620, 190)
        client.sendPointerEvent(620, 190, RfbConstants.buttonLeft);
        client.sendPointerEvent(620, 190, 0);
        await bellCompleter.future.timeout(const Duration(seconds: 5));

        // 5. Click "Doi do phan giai" -> center ~(620, 302)
        client.sendPointerEvent(620, 302, RfbConstants.buttonLeft);
        client.sendPointerEvent(620, 302, 0);
        final newSize =
            await resizeCompleter.future.timeout(const Duration(seconds: 5));
        expect(newSize, equals(<int>[1280, 720]));

        await client.disconnect(notify: false);
      },
    );

    test(
      'streams full RFB session over WebSocketRelayRfbTransport',
      () async {
        // Spin up a local WebSocket relay bridging directly to DemoVncServer
        final httpServer = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        Socket? bridgeTcp;
        httpServer.listen((HttpRequest req) async {
          final ws = await WebSocketTransformer.upgrade(req);
          bridgeTcp = await Socket.connect('127.0.0.1', port);
          ws.add(jsonEncode(<String, Object>{'type': 'ready', 'room': '482915307'}));
          bridgeTcp!.listen(
            (data) {
              if (ws.readyState == WebSocket.open) ws.add(data);
            },
            onDone: () => ws.close(),
          );
          ws.listen(
            (dynamic msg) {
              if (msg is List<int>) bridgeTcp?.add(msg);
            },
            onDone: () => bridgeTcp?.destroy(),
          );
        });

        try {
          final firstFrame = Completer<void>();
          final transport = await WebSocketRelayRfbTransport.connect(
            serverUrl: 'ws://127.0.0.1:${httpServer.port}/ws',
            roomId: '482-915-307',
          );
          final client = RfbClient(
            onFramebufferUpdated: (rgba, w, h) {
              if (!firstFrame.isCompleted && rgba.any((b) => b != 0)) {
                firstFrame.complete();
              }
            },
          );
          final stats = await client.connect(
            transport: transport,
            password: 'demo',
            quality: QualityPreset.medium,
          );
          expect(stats.width, 960);
          expect(stats.height, 540);
          await firstFrame.future.timeout(const Duration(seconds: 5));
          await client.disconnect(notify: false);
        } finally {
          bridgeTcp?.destroy();
          await httpServer.close(force: true);
        }
      },
    );

    test(
      'prompts for password via onPasswordRequired when initial password is empty',
      () async {
        var prompted = false;
        final transport =
            await DirectTcpRfbTransport.connect('127.0.0.1', port);
        final client = RfbClient();
        final stats = await client.connect(
          transport: transport,
          password: '',
          onPasswordRequired: () async {
            prompted = true;
            return 'demo';
          },
        );
        expect(prompted, isTrue);
        expect(stats.width, 960);
        await client.disconnect(notify: false);
      },
    );
  });

  group('AddressBookViewModel Quick Connect & Filtering', () {
    late AddressBookViewModel vm;

    setUp(() async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final repo = ConnectionRepository(storageService: StorageService());
      vm = AddressBookViewModel(repository: repo);
      await vm.load();
    });

    tearDown(() => vm.dispose());

    test('parses IP, RealVNC ::port, display number, 9-digit Relay ID, and demo keyword', () {
      final demo = vm.parseQuickConnect('demo');
      expect(demo?.mode, ConnectionMode.demo);

      final directDefault = vm.parseQuickConnect('192.168.1.25');
      expect(directDefault?.mode, ConnectionMode.direct);
      expect(directDefault?.host, '192.168.1.25');
      expect(directDefault?.port, 5900);

      final doubleColonLow = vm.parseQuickConnect(
        '192.0.2.1::80',
        customName: 'X600',
      );
      expect(doubleColonLow?.host, '192.0.2.1');
      expect(doubleColonLow?.port, 80);
      expect(doubleColonLow?.name, 'X600');
      expect(doubleColonLow?.displayTarget, '192.0.2.1::80');

      final doubleColonStd = vm.parseQuickConnect('192.168.1.10::5900');
      expect(doubleColonStd?.host, '192.168.1.10');
      expect(doubleColonStd?.port, 5900);

      final displayPort = vm.parseQuickConnect('10.0.0.5:2');
      expect(displayPort?.port, 5902);

      final explicitPort = vm.parseQuickConnect('10.0.0.5:5908');
      expect(explicitPort?.port, 5908);

      final relay = vm.parseQuickConnect('482-915-307');
      expect(relay?.mode, ConnectionMode.relay);
      expect(relay?.relayRoomId, '482915307');
    });

    test('filters connections by group and search query', () {
      expect(vm.allConnections.length, greaterThanOrEqualTo(3));
      vm.setSelectedGroup('Dùng thử');
      expect(vm.filteredConnections.length, 1);
      expect(vm.filteredConnections.first.mode, ConnectionMode.demo);

      vm.setSelectedGroup('Tất cả');
      vm.setSearchQuery('Relay');
      expect(
        vm.filteredConnections.every((c) => c.mode == ConnectionMode.relay),
        isTrue,
      );
    });
  });
}
