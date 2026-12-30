import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../../../data/repositories/connection_repository.dart';
import '../../../../data/services/rfb/demo_vnc_server.dart';
import '../../../../data/services/rfb/rfb_client.dart';
import '../../../../data/services/rfb/rfb_protocol.dart';
import '../../../../data/services/rfb/rfb_transport.dart';
import '../../../../domain/models/connection_models.dart';

enum ViewerConnectionState { connecting, connected, disconnected, error }

/// Result of capturing a screenshot during a remote session.
class ScreenshotCaptureResult {
  const ScreenshotCaptureResult({required this.bytes, this.savedFile});
  final Uint8List bytes;
  final File? savedFile;
}

/// User response when a VNC server challenges for a password during handshake.
class PasswordPromptResult {
  const PasswordPromptResult({required this.password, this.remember = true});
  final String password;
  final bool remember;
}

/// ViewModel managing a single live VNC / Relay / Demo remote desktop session.
class ViewerViewModel extends ChangeNotifier {
  ViewerViewModel({
    required this.connection,
    required ConnectionRepository repository,
    String? runtimePassword,
    this.onPasswordPrompt,
  })  : _repository = repository,
        _runtimePassword = runtimePassword ?? connection.password,
        _quality = connection.quality,
        _viewOnly = connection.viewOnly,
        _inputMode = repository.settings.defaultInputMode,
        _autoSyncClipboard = repository.settings.autoSyncClipboard,
        _touchpadSensitivity = repository.settings.touchpadSensitivity;

  final SavedConnection connection;
  final ConnectionRepository _repository;
  final String _runtimePassword;
  final Future<PasswordPromptResult?> Function(String machineName)?
      onPasswordPrompt;

  RfbClient? _client;
  DemoVncServer? _demoServer;

  ViewerConnectionState _state = ViewerConnectionState.connecting;
  String _statusText = 'Đang khởi tạo kết nối...';
  String? _errorMessage;

  ui.Image? _frameImage;
  bool _decodingFrame = false;
  Uint8List? _pendingPixels;
  int _pendingW = 0;
  int _pendingH = 0;

  VncSessionStats _stats = const VncSessionStats();
  QualityPreset _quality;
  InputMode _inputMode;
  ScalingMode _scalingMode = ScalingMode.fit;
  bool _viewOnly;
  bool _autoSyncClipboard;
  double _touchpadSensitivity;

  // Virtual mouse state in remote framebuffer coordinates
  double _cursorX = 320;
  double _cursorY = 200;
  bool _isDraggingLeft = false;

  // Sticky modifier keys on mobile special keys bar
  final Set<int> _activeModifiers = <int>{};

  // Clipboard & Bell
  String _remoteClipboard = '';
  bool _hasUnreadClipboard = false;
  final List<String> _clipboardHistory = <String>[];
  int _bellCount = 0;

  bool _disposed = false;

  ViewerConnectionState get state => _state;
  String get statusText => _statusText;
  String? get errorMessage => _errorMessage;
  ui.Image? get frameImage => _frameImage;
  VncSessionStats get stats => _stats;
  QualityPreset get quality => _quality;
  InputMode get inputMode => _inputMode;
  ScalingMode get scalingMode => _scalingMode;
  bool get viewOnly => _viewOnly;
  bool get autoSyncClipboard => _autoSyncClipboard;
  double get touchpadSensitivity => _touchpadSensitivity;
  double get cursorX => _cursorX;
  double get cursorY => _cursorY;
  bool get isDraggingLeft => _isDraggingLeft;
  Set<int> get activeModifiers => Set<int>.unmodifiable(_activeModifiers);
  String get remoteClipboard => _remoteClipboard;
  bool get hasUnreadClipboard => _hasUnreadClipboard;
  List<String> get clipboardHistory =>
      List<String>.unmodifiable(_clipboardHistory);
  int get bellCount => _bellCount;

  int get remoteWidth => _stats.width > 0 ? _stats.width : (_client?.width ?? 0);
  int get remoteHeight =>
      _stats.height > 0 ? _stats.height : (_client?.height ?? 0);

  void _safeNotify() {
    if (!_disposed) notifyListeners();
  }

  Future<void> connect() async {
    await _cleanupConnection();
    _state = ViewerConnectionState.connecting;
    _errorMessage = null;
    _statusText = switch (connection.mode) {
      ConnectionMode.demo => 'Đang khởi động máy chủ RFB mô phỏng...',
      ConnectionMode.direct =>
        'Đang kết nối trực tiếp tới ${connection.host}:${connection.port}...',
      ConnectionMode.relay =>
        'Đang ghép đôi qua Relay tới phòng ${connection.relayRoomId}...',
    };
    _safeNotify();

    try {
      final RfbTransport transport;
      switch (connection.mode) {
        case ConnectionMode.demo:
          _demoServer = DemoVncServer(
            password: _runtimePassword.isEmpty ? 'demo' : _runtimePassword,
          );
          final demoPort = await _demoServer!.start();
          _statusText = 'Đang xác thực DES VNC tới máy chủ mô phỏng...';
          _safeNotify();
          transport = await DirectTcpRfbTransport.connect('127.0.0.1', demoPort);

        case ConnectionMode.direct:
          if (connection.host.trim().isEmpty) {
            throw const RfbException('Địa chỉ IP/Hostname không được để trống.');
          }
          transport = await DirectTcpRfbTransport.connect(
            connection.host.trim(),
            connection.port,
          );

        case ConnectionMode.relay:
          final relayUrl = connection.relayServerUrl.trim().isNotEmpty
              ? connection.relayServerUrl.trim()
              : _repository.settings.defaultRelayUrl;
          transport = await WebSocketRelayRfbTransport.connect(
            serverUrl: relayUrl,
            roomId: connection.relayRoomId,
            accessCode: connection.relayAccessCode,
          );
      }

      if (_disposed) {
        await transport.close();
        return;
      }

      _statusText = 'Đang bắt tay RFB & đàm phán chất lượng ảnh...';
      _safeNotify();

      final client = RfbClient(
        onFramebufferUpdated: _handleFramebufferUpdated,
        onDesktopResized: _handleDesktopResized,
        onServerClipboard: _handleServerClipboard,
        onBell: _handleBell,
        onStatsUpdated: (s) {
          _stats = s;
          _safeNotify();
        },
        onDisconnected: (reason) {
          if (_disposed) return;
          if (reason != null && reason.isNotEmpty) {
            _state = ViewerConnectionState.error;
            _errorMessage = reason;
          } else {
            _state = ViewerConnectionState.disconnected;
          }
          _safeNotify();
        },
      );
      _client = client;

      final initStats = await client.connect(
        transport: transport,
        password: connection.mode == ConnectionMode.demo &&
                _runtimePassword.isEmpty
            ? 'demo'
            : _runtimePassword,
        onPasswordRequired: onPasswordPrompt == null
            ? null
            : () async {
                final res = await onPasswordPrompt!(connection.name);
                if (res == null) return null;
                if (res.remember) {
                  await _repository.upsertConnection(
                    connection.copyWith(
                      password: res.password,
                      savePassword: true,
                    ),
                  );
                }
                return res.password;
              },
        quality: _quality,
      );

      _stats = initStats;
      _cursorX = initStats.width / 2;
      _cursorY = initStats.height / 2;
      _state = ViewerConnectionState.connected;
      _statusText = 'Đã kết nối: ${initStats.desktopName}';
      _safeNotify();

      // Update last-connected timestamp in Address Book
      await _repository.markConnected(connection.id);
    } catch (e) {
      await _cleanupConnection();
      _state = ViewerConnectionState.error;
      _errorMessage = e is RfbException ? e.message : 'Lỗi kết nối: $e';
      _safeNotify();
    }
  }

  void _handleFramebufferUpdated(Uint8List rgba, int w, int h) {
    if (_disposed || w <= 0 || h <= 0) return;
    if (_decodingFrame) {
      _pendingPixels = Uint8List.fromList(rgba);
      _pendingW = w;
      _pendingH = h;
      return;
    }
    _decodePixelsToImage(Uint8List.fromList(rgba), w, h);
  }

  void _decodePixelsToImage(Uint8List pixels, int w, int h) {
    _decodingFrame = true;
    ui.decodeImageFromPixels(
      pixels,
      w,
      h,
      ui.PixelFormat.rgba8888,
      (ui.Image img) {
        _decodingFrame = false;
        if (_disposed) {
          img.dispose();
          return;
        }
        final old = _frameImage;
        _frameImage = img;
        old?.dispose();
        _safeNotify();

        final next = _pendingPixels;
        if (next != null) {
          final nw = _pendingW;
          final nh = _pendingH;
          _pendingPixels = null;
          _decodePixelsToImage(next, nw, nh);
        }
      },
    );
  }

  void _handleDesktopResized(int w, int h) {
    _stats = _stats.copyWith(width: w, height: h);
    _cursorX = _cursorX.clamp(0, (w - 1).toDouble());
    _cursorY = _cursorY.clamp(0, (h - 1).toDouble());
    _safeNotify();
  }

  void _handleServerClipboard(String text) {
    if (text.isEmpty) return;
    _remoteClipboard = text;
    _hasUnreadClipboard = true;
    _recordClipboardHistory(text);
    if (_autoSyncClipboard) {
      unawaited(Clipboard.setData(ClipboardData(text: text)));
    }
    _safeNotify();
  }

  void _handleBell() {
    _bellCount++;
    HapticFeedback.mediumImpact();
    _safeNotify();
  }

  void _recordClipboardHistory(String text) {
    _clipboardHistory.remove(text);
    _clipboardHistory.insert(0, text);
    if (_clipboardHistory.length > 10) {
      _clipboardHistory.removeLast();
    }
  }

  // ===== Pointer & Touch Controls =====

  void moveCursorRelative(double dx, double dy) {
    if (remoteWidth <= 0 || remoteHeight <= 0) return;
    _cursorX = (_cursorX + dx * _touchpadSensitivity)
        .clamp(0, (remoteWidth - 1).toDouble());
    _cursorY = (_cursorY + dy * _touchpadSensitivity)
        .clamp(0, (remoteHeight - 1).toDouble());
    if (!_viewOnly) {
      _client?.sendPointerEvent(
        _cursorX.round(),
        _cursorY.round(),
        _isDraggingLeft ? RfbConstants.buttonLeft : 0,
      );
    }
    _safeNotify();
  }

  void moveCursorAbsolute(double rx, double ry, {int? buttonMask}) {
    if (remoteWidth <= 0 || remoteHeight <= 0) return;
    _cursorX = rx.clamp(0, (remoteWidth - 1).toDouble());
    _cursorY = ry.clamp(0, (remoteHeight - 1).toDouble());
    if (!_viewOnly) {
      _client?.sendPointerEvent(
        _cursorX.round(),
        _cursorY.round(),
        buttonMask ?? (_isDraggingLeft ? RfbConstants.buttonLeft : 0),
      );
    }
    _safeNotify();
  }

  void clickButton(int buttonMask) {
    if (_viewOnly || _client == null) return;
    final x = _cursorX.round();
    final y = _cursorY.round();
    _client!.sendPointerEvent(x, y, buttonMask);
    _client!.sendPointerEvent(x, y, 0);
  }

  void tapLeft() {
    if (_viewOnly) return;
    if (_isDraggingLeft) {
      // Release drag hold
      _isDraggingLeft = false;
      _client?.sendPointerEvent(_cursorX.round(), _cursorY.round(), 0);
      _safeNotify();
      return;
    }
    clickButton(RfbConstants.buttonLeft);
  }

  void doubleTapLeft() {
    if (_viewOnly) return;
    clickButton(RfbConstants.buttonLeft);
    clickButton(RfbConstants.buttonLeft);
  }

  void tapRight() => clickButton(RfbConstants.buttonRight);

  void tapMiddle() => clickButton(RfbConstants.buttonMiddle);

  void toggleDragHold() {
    if (_viewOnly || _client == null) return;
    _isDraggingLeft = !_isDraggingLeft;
    _client!.sendPointerEvent(
      _cursorX.round(),
      _cursorY.round(),
      _isDraggingLeft ? RfbConstants.buttonLeft : 0,
    );
    HapticFeedback.selectionClick();
    _safeNotify();
  }

  void scrollVertical(int steps) {
    if (_viewOnly || _client == null || steps == 0) return;
    final mask = steps < 0
        ? RfbConstants.buttonWheelUp
        : RfbConstants.buttonWheelDown;
    final count = steps.abs().clamp(1, 5);
    for (var i = 0; i < count; i++) {
      clickButton(mask);
    }
  }

  // ===== Keyboard & Special Keys =====

  void toggleModifier(int keySym) {
    if (_viewOnly || _client == null) return;
    if (_activeModifiers.contains(keySym)) {
      _activeModifiers.remove(keySym);
      _client!.sendKeyEvent(keySym, down: false);
    } else {
      _activeModifiers.add(keySym);
      _client!.sendKeyEvent(keySym, down: true);
    }
    HapticFeedback.selectionClick();
    _safeNotify();
  }

  void releaseAllModifiers() {
    if (_activeModifiers.isEmpty) return;
    for (final mod in _activeModifiers) {
      _client?.sendKeyEvent(mod, down: false);
    }
    _activeModifiers.clear();
    _safeNotify();
  }

  void sendSpecialKey(int keySym) {
    if (_viewOnly || _client == null) return;
    _client!.sendKeyTap(keySym);
    // Auto-release sticky modifiers after sending a key
    if (_activeModifiers.isNotEmpty) {
      releaseAllModifiers();
    }
    HapticFeedback.lightImpact();
  }

  void sendKeyCombo(List<int> keySyms) {
    if (_viewOnly || _client == null) return;
    releaseAllModifiers();
    _client!.sendKeyCombo(keySyms);
    HapticFeedback.mediumImpact();
  }

  void sendTypedText(String text) {
    if (_viewOnly || _client == null || text.isEmpty) return;
    if (_activeModifiers.isNotEmpty) {
      for (final rune in text.runes) {
        _client!.sendKeyTap(RfbKeySyms.fromUnicode(rune));
      }
      releaseAllModifiers();
    } else {
      _client!.sendText(text);
    }
  }

  void sendBackspace() {
    if (_viewOnly || _client == null) return;
    _client!.sendKeyTap(RfbKeySyms.backSpace);
  }

  // ===== Clipboard =====

  void markClipboardRead() {
    if (!_hasUnreadClipboard) return;
    _hasUnreadClipboard = false;
    _safeNotify();
  }

  void sendClipboardToRemote(String text) {
    if (text.isEmpty || _client == null) return;
    _client!.sendClipboard(text);
    _recordClipboardHistory(text);
    _safeNotify();
  }

  Future<String?> pullPhoneClipboardAndSend() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text ?? '';
    if (text.isNotEmpty) {
      sendClipboardToRemote(text);
    }
    return text.isEmpty ? null : text;
  }

  Future<void> copyRemoteClipboardToPhone() async {
    if (_remoteClipboard.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: _remoteClipboard));
    _hasUnreadClipboard = false;
    _safeNotify();
  }

  // ===== Quality, Display & Screenshots =====

  Future<void> setQuality(QualityPreset preset) async {
    _quality = preset;
    _safeNotify();
    await _client?.setQualityPreset(preset);
  }

  void setInputMode(InputMode mode) {
    _inputMode = mode;
    _safeNotify();
  }

  void setScalingMode(ScalingMode mode) {
    _scalingMode = mode;
    _safeNotify();
  }

  void setViewOnly(bool value) {
    _viewOnly = value;
    if (value) {
      _isDraggingLeft = false;
      releaseAllModifiers();
    }
    _safeNotify();
  }

  void setAutoSyncClipboard(bool value) {
    _autoSyncClipboard = value;
    _safeNotify();
  }

  void setTouchpadSensitivity(double value) {
    _touchpadSensitivity = value.clamp(0.5, 3.0);
    _safeNotify();
  }

  void requestFullRefresh() {
    _client?.requestFramebufferUpdate(incremental: false);
  }

  Future<Uint8List?> encodeCurrentFramePng() async {
    final img = _frameImage;
    if (img == null) return null;
    final byteData = await img.toByteData(format: ui.ImageByteFormat.png);
    return byteData?.buffer.asUint8List();
  }

  Future<ScreenshotCaptureResult?> captureScreenshot() async {
    final bytes = await encodeCurrentFramePng();
    if (bytes == null || bytes.isEmpty) return null;
    final file = await _repository.saveScreenshot(connection.name, bytes);
    HapticFeedback.mediumImpact();
    return ScreenshotCaptureResult(bytes: bytes, savedFile: file);
  }

  Future<void> disconnectAndSaveThumbnail() async {
    try {
      final png = await encodeCurrentFramePng();
      if (png != null && png.isNotEmpty) {
        await _repository.markConnected(connection.id, previewPng: png);
      }
    } catch (_) {}
    await _cleanupConnection();
  }

  Future<void> _cleanupConnection() async {
    releaseAllModifiers();
    await _client?.disconnect(notify: false);
    _client = null;
    await _demoServer?.stop();
    _demoServer = null;
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(_cleanupConnection());
    _frameImage?.dispose();
    _frameImage = null;
    super.dispose();
  }
}
