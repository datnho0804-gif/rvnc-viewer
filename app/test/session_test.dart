import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:rvnc_viewer/data/services/rfb/demo_vnc_server.dart';
import 'package:rvnc_viewer/data/services/rfb/rfb_protocol.dart';
import 'package:rvnc_viewer/data/services/rfb/rfb_session.dart';
import 'package:rvnc_viewer/domain/models/connection_models.dart';

/// Puts frames together the way the canvas does, in plain memory.
class _Screen implements RfbSessionListener {
  RfbSession? session;
  bool acknowledge = true;
  int width = 0;
  int height = 0;
  int frames = 0;
  Uint8List pixels = Uint8List(0);
  final Completer<void> firstFrame = Completer<void>();
  final Completer<String> clipboard = Completer<String>();
  final List<(int, int)> pointers = <(int, int)>[];
  final Completer<void> bell = Completer<void>();
  final Completer<String?> closed = Completer<String?>();

  @override
  void onFrame(FrameUpdate update) {
    if (update.width != width || update.height != height) {
      width = update.width;
      height = update.height;
      pixels = Uint8List(width * height * 4);
    }
    for (final patch in update.patches) {
      final rect = patch.rect;
      final source = patch.takePixels();
      expect(source.length, rect.w * rect.h * 4);
      for (var row = 0; row < rect.h; row++) {
        final at = ((rect.y + row) * width + rect.x) * 4;
        pixels.setRange(at, at + rect.w * 4, source, row * rect.w * 4);
      }
    }
    frames++;
    if (acknowledge) session?.frameShown();
    if (!firstFrame.isCompleted) firstFrame.complete();
  }

  @override
  void onCursor(RfbCursor cursor) {}
  @override
  void onPointerMoved(RfbPointerPosition position) =>
      pointers.add((position.x, position.y));
  @override
  void onStats(VncSessionStats stats) {}
  @override
  void onClipboard(String text) {
    if (!clipboard.isCompleted) clipboard.complete(text);
  }

  @override
  void onBell() {
    if (!bell.isCompleted) bell.complete();
  }

  @override
  void onClosed(String? reason) => closed.complete(reason);
}

void main() {
  const patience = Duration(seconds: 8);
  late _Screen screen;
  setUp(() => screen = _Screen());

  Future<VncSessionStats> open(
    SessionTarget target, {
    String password = 'demo',
    Future<String?> Function()? ask,
  }) =>
      RfbSession.open(
        target: target,
        listener: screen,
        onStarted: (s) => screen.session = s,
        password: password,
        onPasswordRequired: ask,
      );

  test('decodes in the background and delivers the whole picture', () async {
    final stats = await open(const DemoTarget());
    expect((stats.width, stats.height), (960, 540));
    await screen.firstFrame.future.timeout(patience);
    expect((screen.width, screen.height), (960, 540));
    expect(screen.pixels.any((b) => b != 0 && b != 255), isTrue);

    // Input reaches the server: this demo button sends its clipboard.
    screen.session!
      ..sendPointer(620, 134, RfbConstants.buttonLeft)
      ..sendPointer(620, 134, 0);
    expect(
      await screen.clipboard.future.timeout(patience),
      contains('Demo HP Viewer'),
    );
    screen.session!
      ..sendPointer(620, 190, RfbConstants.buttonLeft)
      ..sendPointer(620, 190, 0);
    await screen.bell.future.timeout(patience);
    screen.session!.close();
  });

  test('waits for the screen before sending more frames', () async {
    screen.acknowledge = false;
    await open(const DemoTarget());
    await screen.firstFrame.future.timeout(patience);
    // The demo desktop keeps changing while nothing is acknowledged.
    await Future<void>.delayed(const Duration(milliseconds: 2500));
    expect(screen.frames, 1);
    screen.acknowledge = true;
    screen.session!.frameShown();
    await Future<void>.delayed(const Duration(milliseconds: 2500));
    expect(screen.frames, greaterThan(1));
    screen.session!.close();
  });

  test('asks for the password and reports a wrong one', () async {
    var asked = 0;
    await open(
      const DemoTarget(),
      password: '',
      ask: () async {
        asked++;
        return 'demo';
      },
    );
    expect(asked, 1);
    screen.session!.close();

    screen = _Screen();
    await expectLater(
      open(const DemoTarget(), password: 'sai'),
      throwsA(
        isA<RfbException>()
            .having((e) => e.kind, 'kind', RfbErrorKind.wrongPassword),
      ),
    );
  });

  test('explains an address nobody answers on', () async {
    await expectLater(
      open(const DirectTarget(host: '127.0.0.1', port: 1)),
      throwsA(
        isA<RfbException>().having((e) => e.kind, 'kind', RfbErrorKind.network),
      ),
    );
  });

  test('can be cancelled while connecting', () async {
    final opening = open(const DemoTarget());
    screen.session!.close();
    await expectLater(
      opening,
      throwsA(
        isA<RfbException>()
            .having((e) => e.kind, 'kind', RfbErrorKind.cancelled),
      ),
    );
  });

  test('follows the mouse of the computer itself', () async {
    // The smallest possible server: no password, a 1×1 screen, and one update
    // holding both kinds of pointer report and a pixel.
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((socket) {
      var step = 0;
      socket.add(ascii.encode('RFB 003.008\n'));
      socket.listen((_) {
        final reply = switch (step++) {
          0 => <int>[1, 1],
          1 => <int>[0, 0, 0, 0],
          2 => <int>[
              0, 1, 0, 1, //
              32, 24, 0, 1, 0, 255, 0, 255, 0, 255, 16, 8, 0, 0, 0, 0,
              0, 0, 0, 1, 65,
            ],
          3 => <int>[
              0, 0, 0, 3, //
              0, 7, 1, 2, 0, 0, 0, 0, 0xff, 0xff, 0xff, 0x18,
              0, 9, 0, 4, 0, 0, 0, 0, 0x57, 0x4d, 0x56, 0x66,
              0, 0, 0, 0, 0, 1, 0, 1, 0, 0, 0, 0, 1, 2, 3, 0,
            ],
          _ => const <int>[],
        };
        socket.add(reply);
      });
    });
    await open(DirectTarget(host: '127.0.0.1', port: server.port));
    await screen.firstFrame.future.timeout(patience);
    expect(screen.pointers, <(int, int)>[(7, 258), (9, 4)]);
    screen.session!.close();
    await server.close();
  });

  test('reports when the server goes away', () async {
    final server = DemoVncServer(password: 'demo');
    final port = await server.start();
    await open(DirectTarget(host: '127.0.0.1', port: port));
    await screen.firstFrame.future.timeout(patience);
    await server.stop();
    expect(await screen.closed.future.timeout(patience), isNotNull);
  });
}
