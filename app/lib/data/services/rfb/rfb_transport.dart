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
      throw RfbException(
        _explain(e, host, port),
        kind: RfbErrorKind.network,
      );
    }
  }

  /// Turns an OS error into what to check on the remote computer.
  static String _explain(SocketException e, String host, int port) {
    final code = e.osError?.errorCode;
    if (code == 111 || code == 61 || code == 10061) {
      return 'Máy $host đang bật nhưng không có VNC Server ở cổng $port. '
          'Mở VNC Server trên máy đó, hoặc kiểm tra lại số cổng.';
    }
    if (e.message.contains('host lookup')) {
      return 'Không tìm thấy máy tên "$host". Thử nhập địa chỉ IP thay cho '
          'tên máy.';
    }
    return 'Máy $host không trả lời. Kiểm tra máy đang bật, cùng mạng Wi-Fi '
        'với thiết bị này, và tường lửa đã cho phép cổng $port.';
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
      // Let queued input reach the server, but do not hang on a dead link.
      await _socket.close().timeout(const Duration(milliseconds: 500));
    } catch (_) {}
    _socket.destroy();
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
      throw RfbException(
        'Máy chủ Relay ${uri.host} không trả lời. Kiểm tra địa chỉ Relay và '
        'kết nối Internet.',
        kind: RfbErrorKind.network,
      );
    } catch (e) {
      throw RfbException(
        'Không kết nối được tới máy chủ Relay ${uri.host}. Kiểm tra địa chỉ '
        'Relay và kết nối Internet.',
        kind: RfbErrorKind.network,
      );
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
                    const RfbException(
                      'Host Agent trên máy đích đã ngắt kết nối.',
                      kind: RfbErrorKind.network,
                    ),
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
              'Máy chủ Relay đóng kết nối trước khi gặp được máy đích.',
              kind: RfbErrorKind.network,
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
          'Máy đích chưa trả lời qua Relay. Kiểm tra Host Agent trên máy đó '
          'còn chạy và mã 9 số còn đúng.',
          kind: RfbErrorKind.network,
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
