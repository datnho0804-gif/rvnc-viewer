import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'rfb_protocol.dart';

/// Abstract byte-stream transport for RFB (Direct TCP or WebSocket Relay).
abstract class RfbTransport {
  Stream<Uint8List> get stream;
  String get description;
  void send(List<int> data);
  Future<void> flush();
  Future<void> close();
}

/// Direct TCP socket transport for LAN / IP:Port VNC servers.
class DirectTcpRfbTransport implements RfbTransport {
  DirectTcpRfbTransport._(this._socket, this.description);

  final Socket _socket;

  @override
  final String description;

  @override
  Stream<Uint8List> get stream => _socket;

  static Future<DirectTcpRfbTransport> connect(
    String host,
    int port, {
    Duration timeout = const Duration(seconds: 10),
  }) async {
    try {
      final socket = await Socket.connect(host, port, timeout: timeout);
      socket.setOption(SocketOption.tcpNoDelay, true);
      return DirectTcpRfbTransport._(socket, '$host:$port');
    } on SocketException catch (e) {
      throw RfbException('Không thể kết nối tới $host:$port (${e.message})');
    } on TimeoutException {
      throw RfbException('Quá thời gian kết nối tới $host:$port.');
    }
  }

  @override
  void send(List<int> data) {
    _socket.add(data);
  }

  @override
  Future<void> flush() => _socket.flush();

  @override
  Future<void> close() async {
    try {
      await _socket.close();
    } catch (_) {
      _socket.destroy();
    }
  }
}

/// WebSocket Relay transport that tunnels raw RFB bytes over HTTPS/WSS.
///
/// Connects to `ws(s)://<relay>/ws?role=viewer&room=<id>&secret=<code?>`,
/// waits for the JSON `{"type":"ready"}` handshake from the Relay Server,
/// then transparently bridges binary frames to [RfbClient].
class WebSocketRelayRfbTransport implements RfbTransport {
  WebSocketRelayRfbTransport._(
    this._ws,
    this._controller,
    this._subscription,
    this.description,
  );

  final WebSocket _ws;
  final StreamController<Uint8List> _controller;
  final StreamSubscription<dynamic> _subscription;

  @override
  final String description;

  @override
  Stream<Uint8List> get stream => _controller.stream;

  static Uri buildRelayUri({
    required String serverUrl,
    required String roomId,
    String accessCode = '',
  }) {
    var normalized = serverUrl.trim();
    if (normalized.isEmpty) {
      throw const RfbException('Chưa cấu hình địa chỉ máy chủ Relay.');
    }
    if (normalized.startsWith('http://')) {
      normalized = 'ws://${normalized.substring(7)}';
    } else if (normalized.startsWith('https://')) {
      normalized = 'wss://${normalized.substring(8)}';
    } else if (!normalized.startsWith('ws://') &&
        !normalized.startsWith('wss://')) {
      normalized = 'wss://$normalized';
    }

    final base = Uri.parse(normalized);
    final cleanRoom = roomId.replaceAll(RegExp(r'[^a-zA-Z0-9_]'), '');
    if (cleanRoom.isEmpty) {
      throw const RfbException('Mã phòng Relay (Room ID) không hợp lệ.');
    }

    final params = Map<String, String>.from(base.queryParameters)
      ..['role'] = 'viewer'
      ..['room'] = cleanRoom;
    if (accessCode.trim().isNotEmpty) {
      params['secret'] = accessCode.trim();
    }

    final path = (base.path.isEmpty || base.path == '/') ? '/ws' : base.path;
    return base.replace(path: path, queryParameters: params);
  }

  static Future<WebSocketRelayRfbTransport> connect({
    required String serverUrl,
    required String roomId,
    String accessCode = '',
    Duration timeout = const Duration(seconds: 12),
  }) async {
    final uri = buildRelayUri(
      serverUrl: serverUrl,
      roomId: roomId,
      accessCode: accessCode,
    );

    final WebSocket ws;
    try {
      ws = await WebSocket.connect(uri.toString()).timeout(timeout);
      ws.pingInterval = const Duration(seconds: 20);
    } on TimeoutException {
      throw RfbException('Quá thời gian kết nối tới máy chủ Relay (${uri.host}).');
    } catch (e) {
      throw RfbException('Không thể kết nối máy chủ Relay (${uri.host}): $e');
    }

    final controller = StreamController<Uint8List>();
    final readyCompleter = Completer<void>();
    var handshakeDone = false;

    final sub = ws.listen(
      (dynamic message) {
        if (message is String) {
          // Control JSON frame from Relay Server
          try {
            final decoded = jsonDecode(message);
            if (decoded is Map<String, dynamic>) {
              final type = decoded['type'] as String?;
              if (type == 'ready') {
                handshakeDone = true;
                if (!readyCompleter.isCompleted) readyCompleter.complete();
              } else if (type == 'error') {
                final errMsg =
                    (decoded['message'] as String?) ?? 'Lỗi máy chủ Relay.';
                if (!readyCompleter.isCompleted) {
                  readyCompleter.completeError(RfbException(errMsg));
                } else if (!controller.isClosed) {
                  controller.addError(RfbException(errMsg));
                  controller.close();
                }
              } else if (type == 'peer_disconnected') {
                if (!controller.isClosed) {
                  controller.addError(
                    const RfbException('Máy chủ Host ở đầu xa đã ngắt kết nối.'),
                  );
                  controller.close();
                }
              }
            }
          } catch (_) {
            // Ignore malformed text frame after handshake
          }
          return;
        }

        if (message is List<int>) {
          if (!handshakeDone) {
            handshakeDone = true;
            if (!readyCompleter.isCompleted) readyCompleter.complete();
          }
          if (!controller.isClosed) {
            controller.add(
              message is Uint8List ? message : Uint8List.fromList(message),
            );
          }
        }
      },
      onError: (Object err) {
        if (!readyCompleter.isCompleted) {
          readyCompleter.completeError(RfbException('Lỗi Relay WebSocket: $err'));
        }
        if (!controller.isClosed) {
          controller.addError(err);
          controller.close();
        }
      },
      onDone: () {
        if (!readyCompleter.isCompleted) {
          readyCompleter.completeError(
            const RfbException(
              'Máy chủ Relay đóng kết nối trước khi ghép đôi với Host.',
            ),
          );
        }
        if (!controller.isClosed) {
          controller.close();
        }
      },
    );

    try {
      await readyCompleter.future.timeout(
        timeout,
        onTimeout: () => throw const RfbException(
          'Hết thời gian chờ máy đích (Host) phản hồi trên Relay.',
        ),
      );
    } catch (_) {
      await sub.cancel();
      await ws.close();
      await controller.close();
      rethrow;
    }

    return WebSocketRelayRfbTransport._(
      ws,
      controller,
      sub,
      'Relay $roomId @ ${uri.host}',
    );
  }

  @override
  void send(List<int> data) {
    if (_ws.readyState == WebSocket.open) {
      _ws.add(data is Uint8List ? data : Uint8List.fromList(data));
    }
  }

  @override
  Future<void> flush() async {}

  @override
  Future<void> close() async {
    await _subscription.cancel();
    try {
      await _ws.close();
    } catch (_) {}
    if (!_controller.isClosed) {
      await _controller.close();
    }
  }
}
