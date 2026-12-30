import 'dart:async';
import 'dart:isolate';
import 'dart:typed_data';

import '../../../domain/models/connection_models.dart';
import 'demo_vnc_server.dart';
import 'dirty_region.dart';
import 'rfb_client.dart';
import 'rfb_protocol.dart';
import 'rfb_transport.dart';

/// Where a session connects to.
sealed class SessionTarget {
  const SessionTarget();
}

class DirectTarget extends SessionTarget {
  const DirectTarget({required this.host, required this.port});
  final String host;
  final int port;
}

class RelayTarget extends SessionTarget {
  const RelayTarget({
    required this.serverUrl,
    required this.roomId,
    this.accessCode = '',
  });
  final String serverUrl;
  final String roomId;
  final String accessCode;
}

/// The built-in demo computer, served from its own isolate.
class DemoTarget extends SessionTarget {
  const DemoTarget({this.password = 'demo'});
  final String password;
}

/// One changed area of the remote screen, ready to upload.
class FramePatch {
  const FramePatch(this.rect, this._data);
  final PixelRect rect;
  final TransferableTypedData _data;

  /// RGBA8888 pixels. Can only be read once.
  Uint8List takePixels() => _data.materialize().asUint8List();
}

/// Everything that changed on the remote screen since the previous frame.
class FrameUpdate {
  const FrameUpdate({
    required this.width,
    required this.height,
    required this.patches,
  });
  final int width;
  final int height;
  final List<FramePatch> patches;
}

/// Receives session events on the UI isolate.
abstract interface class RfbSessionListener {
  void onFrame(FrameUpdate update);
  void onCursor(RfbCursor cursor);
  void onPointerMoved(RfbPointerPosition position);
  void onStats(VncSessionStats stats);
  void onClipboard(String text);
  void onBell();
  void onClosed(String? reason);
}

/// A live RFB connection whose network traffic, decompression and pixel
/// decoding all run on a background isolate, so the UI never waits for them.
class RfbSession {
  RfbSession._(this._listener);

  final RfbSessionListener _listener;
  final ReceivePort _events = ReceivePort();
  final Completer<VncSessionStats> _ready = Completer<VncSessionStats>();
  Future<String?> Function()? _onPasswordRequired;
  Isolate? _isolate;
  SendPort? _commands;
  bool _closed = false;

  /// Starts connecting. Completes once the remote desktop is ready, or fails
  /// with an [RfbException]. [onStarted] receives the session immediately so
  /// the caller can cancel it with [close] before it is ready.
  static Future<VncSessionStats> open({
    required SessionTarget target,
    required RfbSessionListener listener,
    required void Function(RfbSession session) onStarted,
    String password = '',
    QualityPreset quality = QualityPreset.auto,
    Future<String?> Function()? onPasswordRequired,
  }) async {
    final session = RfbSession._(listener)
      .._onPasswordRequired = onPasswordRequired;
    // Closing before the isolate is up fails this before anyone awaits it.
    session._ready.future.ignore();
    onStarted(session);
    session._events.listen(session._handleEvent);
    try {
      session._isolate = await Isolate.spawn(
        _workerMain,
        _WorkerConfig(
          events: session._events.sendPort,
          target: target,
          password: password,
          quality: quality,
          canAskPassword: onPasswordRequired != null,
        ),
        debugName: 'rfb-session',
        onExit: session._events.sendPort,
      );
    } catch (e) {
      session._shutDown();
      throw RfbException('Không khởi tạo được phiên: $e');
    }
    if (session._closed) session._isolate?.kill();
    return session._ready.future;
  }

  void _handleEvent(Object? event) {
    if (_closed) return;
    switch (event) {
      case SendPort():
        _commands = event;
      case VncSessionStats():
        if (!_ready.isCompleted) {
          _ready.complete(event);
        } else {
          _listener.onStats(event);
        }
      case FrameUpdate():
        _listener.onFrame(event);
      case RfbCursor():
        _listener.onCursor(event);
      case RfbPointerPosition():
        _listener.onPointerMoved(event);
      case _ClipboardEvent():
        _listener.onClipboard(event.text);
      case _BellEvent():
        _listener.onBell();
      case _PasswordRequest():
        unawaited(_answerPassword());
      case _FailedEvent():
        if (!_ready.isCompleted) {
          _ready.completeError(RfbException(event.message, kind: event.kind));
        }
        _shutDown();
      case _ClosedEvent():
        _shutDown();
        _listener.onClosed(event.reason);
      case null:
        // The isolate exited without saying goodbye.
        const reason = 'Phiên điều khiển bị dừng đột ngột.';
        final wasReady = _ready.isCompleted;
        if (!wasReady) _ready.completeError(const RfbException(reason));
        _shutDown();
        if (wasReady) _listener.onClosed(reason);
    }
  }

  Future<void> _answerPassword() async {
    final answer = await _onPasswordRequired?.call();
    _commands?.send(_PasswordAnswer(answer));
  }

  void _send(Object command) => _commands?.send(command);

  /// Tells the worker the last [FrameUpdate] is on screen, so it may send the
  /// next one. Changes arriving in between are merged, never queued up.
  void frameShown() => _send(const _FrameShown());

  void sendPointer(int x, int y, int buttons) =>
      _send(_Pointer(x, y, buttons));

  void sendKey(int keySym, {required bool down}) => _send(_Key(keySym, down));

  void sendKeyTap(int keySym) {
    sendKey(keySym, down: true);
    sendKey(keySym, down: false);
  }

  void sendText(String text) => _send(_Text(text));

  void sendClipboard(String text) => _send(_ClipboardEvent(text));

  void setQuality(QualityPreset preset) => _send(_Quality(preset));

  void setPaused(bool paused) => _send(_Pause(paused));

  /// Sends the whole screen to the UI again and asks the server for fresh
  /// pixels when [fromServer] is set.
  void refresh({bool fromServer = false}) => _send(_Refresh(fromServer));

  void requestDesktopSize(int width, int height) => _send(_Resize(width, height));

  void close() {
    if (_closed) return;
    final commands = _commands;
    if (commands != null) {
      // The worker closes its socket politely, then exits by itself.
      commands.send(const _Close());
    } else {
      _isolate?.kill();
    }
    if (!_ready.isCompleted) {
      _ready.completeError(
        const RfbException('Đã hủy kết nối.', kind: RfbErrorKind.cancelled),
      );
    }
    _shutDown();
  }

  void _shutDown() {
    _closed = true;
    _events.close();
  }
}

// ===== Messages =====

class _WorkerConfig {
  const _WorkerConfig({
    required this.events,
    required this.target,
    required this.password,
    required this.quality,
    required this.canAskPassword,
  });
  final SendPort events;
  final SessionTarget target;
  final String password;
  final QualityPreset quality;
  final bool canAskPassword;
}

class _ClipboardEvent {
  const _ClipboardEvent(this.text);
  final String text;
}

class _BellEvent {
  const _BellEvent();
}

class _PasswordRequest {
  const _PasswordRequest();
}

class _FailedEvent {
  const _FailedEvent(this.message, this.kind);
  final String message;
  final RfbErrorKind kind;
}

class _ClosedEvent {
  const _ClosedEvent(this.reason);
  final String? reason;
}

class _PasswordAnswer {
  const _PasswordAnswer(this.password);
  final String? password;
}

class _FrameShown {
  const _FrameShown();
}

class _Pointer {
  const _Pointer(this.x, this.y, this.buttons);
  final int x;
  final int y;
  final int buttons;
}

class _Key {
  const _Key(this.keySym, this.down);
  final int keySym;
  final bool down;
}

class _Text {
  const _Text(this.text);
  final String text;
}

class _Quality {
  const _Quality(this.preset);
  final QualityPreset preset;
}

class _Pause {
  const _Pause(this.paused);
  final bool paused;
}

class _Refresh {
  const _Refresh(this.fromServer);
  final bool fromServer;
}

class _Resize {
  const _Resize(this.width, this.height);
  final int width;
  final int height;
}

class _Close {
  const _Close();
}

// ===== Worker isolate =====

void _workerMain(_WorkerConfig config) {
  unawaited(_Worker(config).run());
}

class _Worker {
  _Worker(this.config);

  final _WorkerConfig config;
  final ReceivePort _commands = ReceivePort();
  late final RfbClient _client;
  Isolate? _demoIsolate;
  Completer<String?>? _passwordAnswer;
  bool _uiBusy = false;
  bool _closing = false;

  void _emit(Object event) => config.events.send(event);

  Future<void> run() async {
    _commands.listen(_handleCommand);
    _emit(_commands.sendPort);

    _client = RfbClient(
      onFramebufferUpdated: (_, _, _) => _flushFrame(),
      onServerClipboard: (text) => _emit(_ClipboardEvent(text)),
      onBell: () => _emit(const _BellEvent()),
      onCursorUpdated: _emit,
      onPointerMoved: _emit,
      onStatsUpdated: _emit,
      onDisconnected: (reason) {
        _emit(_ClosedEvent(reason));
        unawaited(_finish());
      },
    );

    try {
      final transport = await _openTransport();
      if (_closing) {
        await transport.close();
        return;
      }
      final stats = await _client.connect(
        transport: transport,
        password: config.password,
        quality: config.quality,
        onPasswordRequired: config.canAskPassword ? _askPassword : null,
      );
      _emit(stats);
    } catch (e) {
      _emit(
        e is RfbException
            ? _FailedEvent(e.message, e.kind)
            : _FailedEvent('Không kết nối được: $e', RfbErrorKind.other),
      );
      await _finish();
    }
  }

  Future<RfbTransport> _openTransport() async {
    switch (config.target) {
      case DirectTarget(:final host, :final port):
        return DirectTcpRfbTransport.connect(host, port);
      case RelayTarget(:final serverUrl, :final roomId, :final accessCode):
        return WebSocketRelayRfbTransport.connect(
          serverUrl: serverUrl,
          roomId: roomId,
          accessCode: accessCode,
        );
      case DemoTarget(:final password):
        // The demo server draws a whole desktop in software. Keep that work
        // away from the decoder as well.
        final started = ReceivePort();
        _demoIsolate = await Isolate.spawn(
          _demoMain,
          (started.sendPort, password),
          debugName: 'demo-vnc-server',
        );
        final port = await started.first as int;
        return DirectTcpRfbTransport.connect('127.0.0.1', port);
    }
  }

  Future<String?> _askPassword() {
    final answer = _passwordAnswer = Completer<String?>();
    _emit(const _PasswordRequest());
    return answer.future;
  }

  void _handleCommand(Object? command) {
    switch (command) {
      case _FrameShown():
        _uiBusy = false;
        _flushFrame();
      case _Pointer():
        _client.sendPointerEvent(command.x, command.y, command.buttons);
      case _Key():
        _client.sendKeyEvent(command.keySym, down: command.down);
      case _Text():
        _client.sendText(command.text);
      case _ClipboardEvent():
        _client.sendClipboard(command.text);
      case _Quality():
        unawaited(_client.setQualityPreset(command.preset));
      case _Pause():
        _client.setPaused(command.paused);
      case _Refresh():
        _client.dirty?.markAll(_client.width, _client.height);
        _uiBusy = false;
        _flushFrame();
        if (command.fromServer) {
          _client.requestFramebufferUpdate(incremental: false);
        }
      case _Resize():
        _client.requestDesktopSize(command.width, command.height);
      case _PasswordAnswer():
        final waiting = _passwordAnswer;
        _passwordAnswer = null;
        waiting?.complete(command.password);
      case _Close():
        unawaited(_finish());
    }
  }

  /// Hands the changed pixels to the UI unless it is still busy with the
  /// previous ones. In that case they keep accumulating in the dirty region.
  void _flushFrame() {
    final dirty = _client.dirty;
    final pixels = _client.framebuffer;
    if (_uiBusy || dirty == null || dirty.isEmpty || pixels == null) return;
    _uiBusy = true;

    final width = _client.width;
    final stride = width * 4;
    _emit(
      FrameUpdate(
        width: width,
        height: _client.height,
        patches: <FramePatch>[
          for (final r in dirty.take())
            FramePatch(
              r,
              TransferableTypedData.fromList(<TypedData>[
                if (r.w == width)
                  Uint8List.sublistView(
                    pixels,
                    r.y * stride,
                    r.bottom * stride,
                  )
                else
                  for (var row = r.y; row < r.bottom; row++)
                    Uint8List.sublistView(
                      pixels,
                      row * stride + r.x * 4,
                      row * stride + r.right * 4,
                    ),
              ]),
            ),
        ],
      ),
    );
  }

  Future<void> _finish() async {
    if (_closing) return;
    _closing = true;
    _commands.close();
    _passwordAnswer?.complete(null);
    _passwordAnswer = null;
    await _client.disconnect(notify: false);
    _demoIsolate?.kill(priority: Isolate.immediate);
    Isolate.exit();
  }
}

Future<void> _demoMain((SendPort, String) args) async {
  final (started, password) = args;
  final server = DemoVncServer(password: password);
  started.send(await server.start());
}
